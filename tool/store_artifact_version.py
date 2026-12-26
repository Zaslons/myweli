#!/usr/bin/env python3
"""Refuse a store artifact that does not carry the version and build asked for.

    python3 -I tool/store_artifact_version.py <MyWeli.ipa | app.aab> VERSION BUILD
    python3 -I tool/store_artifact_version.py --self-test
    python3 -I tool/store_artifact_version.py --stamp PATH VERSION BUILD

Each app carries its own version in the stores (mobile/store_versions.yaml,
docs/design/store-version-per-app.md). tool/release_build.sh hands the number
to `flutter build` as `--build-name`, next to `--build-number`. A flag passed
is not a number carried: this reads the numbers in the file that goes to the
store, before anything says how to send it.

  * an IPA: the app's own `Payload/<name>.app/Info.plist`,
    `CFBundleShortVersionString` and `CFBundleVersion`. Read on build 1005's
    IPA (2026-12-26): 0.0.2 and 1005.
  * an AAB: `base/manifest/AndroidManifest.xml`, which bundletool keeps as
    aapt2's protobuf `XmlNode`: the root `<manifest>` element's
    `android:versionName` and `android:versionCode`. Each is there as text;
    `versionCode` is there a second time, compiled as a whole number, and the
    two must agree. Read on MyWeli Pro's build 960's bundle (2026-12-26):
    0.0.2 and 960, compiled 960.

Both must be exactly the numbers given. Fails closed: anything it cannot read
is a refusal (exit 1). If a later Android build tool writes the manifest
another way, this refuses a good bundle: read the new format, then change the
reader. Do not skip the check to make a build pass.

`--stamp` sets the two numbers inside an existing IPA or AAB (an empty string
leaves that number out). It is test support for
mobile/test/infra/release_build_test.dart, whose stub `flutter` needs an
artifact this script will judge.
"""

import os
import plistlib
import re
import sys
import tempfile
import warnings
import zipfile

# The app's own Info.plist: one level under Payload/, never a framework's or
# an extension's, which sit deeper.
_IPA_PLIST = re.compile(r'^Payload/[^/]+\.app/Info\.plist$')
_MANIFEST = 'base/manifest/AndroidManifest.xml'
_ANDROID = 'http://schemas.android.com/apk/res/android'


class Refused(Exception):
    """The artifact must not ship."""


# --- aapt2's protobuf XmlNode, as much of it as the manifest's root needs ----
#
# message XmlNode      { XmlElement element = 1; string text = 2;
#                        SourcePosition source = 3; }
# message XmlElement   { repeated XmlNamespace namespace_declaration = 1;
#                        string namespace_uri = 2; string name = 3;
#                        repeated XmlAttribute attribute = 4;
#                        repeated XmlNode child = 5; }
# message XmlAttribute { string namespace_uri = 1; string name = 2;
#                        string value = 3; SourcePosition source = 4;
#                        uint32 resource_id = 5; Item compiled_item = 6; }
# message Item         { String str = 2; RawString raw_str = 3;
#                        Primitive prim = 7; ... }   (each string: value = 1)
# message Primitive    { int32 int_decimal_value = 6; ... }


def _varint(data, i):
    value = shift = 0
    while True:
        if i >= len(data) or shift > 63:
            raise ValueError('truncated number')
        byte = data[i]
        i += 1
        value |= (byte & 0x7F) << shift
        if not byte & 0x80:
            return value, i
        shift += 7


def _fields(data):
    """Each field of a protobuf message: (number, wire type, value)."""
    i = 0
    while i < len(data):
        key, i = _varint(data, i)
        number, wire = key >> 3, key & 7
        if wire == 0:
            value, i = _varint(data, i)
        elif wire == 2:
            size, i = _varint(data, i)
            value = data[i:i + size]
            i += size
        elif wire in (1, 5):
            size = 8 if wire == 1 else 4
            value = data[i:i + size]
            i += size
        else:
            raise ValueError(f'unknown wire type {wire}')
        if i > len(data):
            raise ValueError('truncated field')
        yield number, wire, value


def _manifest_numbers(data):
    """(versionName, versionCode) of the root <manifest>, None where absent."""
    roots = [v for n, w, v in _fields(data) if n == 1 and w == 2]
    if len(roots) != 1:
        raise ValueError('no root element')
    name = None
    found = {}
    for number, wire, value in _fields(roots[0]):
        if wire != 2:
            continue
        if number == 3:
            name = value.decode('utf-8')
        elif number == 4:
            # Only fields 1 to 3 are text. The compiled item (6) is a message
            # whose bytes are not UTF-8; the resource id (5) is a number.
            attribute = {}
            compiled = None
            for n, w, v in _fields(value):
                if w == 2 and n <= 3:
                    attribute[n] = v.decode('utf-8')
                elif w == 2 and n == 6:
                    compiled = v
            key = attribute.get(2)
            if attribute.get(1) == _ANDROID and key in ('versionName',
                                                        'versionCode'):
                if key in found:
                    raise ValueError(f'two android:{key}')
                text = attribute.get(3)
                if compiled is not None:
                    _agrees(key, text, compiled)
                found[key] = text
    if name != 'manifest':
        raise ValueError('the root element is not <manifest>')
    return found.get('versionName'), found.get('versionCode')


def _agrees(key, text, compiled):
    """The compiled form of an attribute says what its text says, or raise.

    The text is what a person reads; the compiled item is what Android's
    tools turn into the installed manifest. A bundle where the two differ
    would be judged on one and installed with the other.
    """
    item = {n: v for n, w, v in _fields(compiled) if w == 2}
    if key == 'versionCode':
        numbers = [v for n, w, v in _fields(item.get(7, b''))
                   if n == 6 and w == 0]
        if len(numbers) != 1:
            raise ValueError('android:versionCode is not compiled as a whole '
                             'number')
        said = str(numbers[0])
    else:
        strings = [v for n in (2, 3) if n in item
                   for m, w, v in _fields(item[n]) if m == 1 and w == 2]
        if len(strings) != 1:
            raise ValueError(f'android:{key} is not compiled as text')
        said = strings[0].decode('utf-8')
    if said != text:
        raise ValueError(f'android:{key} says {text} as text and {said} '
                         'compiled')


def _numbers(path):
    """(kind, version, build) as the artifact holds them, None where absent."""
    if not os.path.isfile(path):
        raise Refused(f'{path}: no such file')
    kind = os.path.splitext(path)[1].lower()
    if kind not in ('.ipa', '.aab'):
        raise Refused(f'{path}: neither an .ipa nor an .aab')
    try:
        archive = zipfile.ZipFile(path)
    except (zipfile.BadZipFile, OSError) as e:
        raise Refused(f'{path}: not a readable archive ({e})')
    with archive:
        if kind == '.ipa':
            names = [n for n in archive.namelist() if _IPA_PLIST.match(n)]
            if len(names) != 1:
                raise Refused(
                    f'{path}: {len(names)} Payload/<name>.app/Info.plist, '
                    'expected exactly one'
                )
            try:
                plist = plistlib.loads(archive.read(names[0]))
            except Exception as e:  # not a plist, or a corrupt member
                raise Refused(f'{names[0]}: unreadable ({e})')
            if not isinstance(plist, dict):
                raise Refused(f'{names[0]}: not a dictionary')
            return ('IPA', plist.get('CFBundleShortVersionString'),
                    plist.get('CFBundleVersion'))
        count = archive.namelist().count(_MANIFEST)
        if count != 1:
            raise Refused(f'{path}: {count} {_MANIFEST}, expected exactly one')
        try:
            version, build = _manifest_numbers(archive.read(_MANIFEST))
        except Exception as e:  # not the format this reads
            raise Refused(f'{_MANIFEST}: unreadable ({e})')
        return 'AAB', version, build


def verify(path, version, build):
    """Return the verdict line, or raise Refused."""
    kind, found_version, found_build = _numbers(path)
    for what, found, wanted in (('version', found_version, version),
                                ('build', found_build, build)):
        if not isinstance(found, str) or not found:
            raise Refused(f'{path}: the {kind} holds no {what}')
        if found != wanted:
            raise Refused(
                f'{path}: the {kind} holds {what} {found}, not {wanted}'
            )
    return f'{path}: version {found_version}, build {found_build}'


# --- fixtures and self-test --------------------------------------------------


def _enc_varint(value):
    out = bytearray()
    while True:
        byte = value & 0x7F
        value >>= 7
        if value:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            return bytes(out)


def _ld(number, payload):
    return _enc_varint(number << 3 | 2) + _enc_varint(len(payload)) + payload


def _attribute(name, value, namespace=_ANDROID):
    head = _ld(1, namespace.encode()) if namespace else b''
    return _ld(4, head + _ld(2, name.encode()) + _ld(3, value.encode()))


def _manifest(version, build, namespace=_ANDROID, root='manifest'):
    """A manifest as bundletool keeps one, with the numbers given."""
    attributes = b''
    if build:
        attributes += _attribute('versionCode', build, namespace)
    if version:
        attributes += _attribute('versionName', version, namespace)
    attributes += _attribute('package', 'com.example.app', '')
    return _ld(1, _ld(3, root.encode()) + attributes)


def _vi(number, value):
    return _enc_varint(number << 3) + _enc_varint(value)


def _real_manifest(version, build, compiled=None, twice=False):
    """A manifest with what build 960's holds and `_manifest` leaves out.

    A source position on the node, a namespace declaration, and on each
    attribute a source position, a resource id (a number, not a
    length-delimited field) and, on `versionCode`, the compiled whole number,
    whose bytes are not UTF-8 for a number like 960. Then a child element.
    [compiled] replaces the compiled item of `versionCode`.
    """
    source = _ld(4, _vi(1, 2))
    whole = lambda n: _ld(6, _ld(7, _vi(6, n)))  # noqa: E731
    if compiled is None:
        compiled = whole(int(build))
    name = (_ld(4, _ld(1, _ANDROID.encode()) + _ld(2, b'versionName')
                + _ld(3, version.encode()) + source + _vi(5, 0x0101021c)))
    element = (
        _ld(1, _ld(1, b'android') + _ld(2, _ANDROID.encode())
            + _ld(3, _vi(1, 2)))
        + _ld(3, b'manifest')
        + _ld(4, _ld(1, _ANDROID.encode()) + _ld(2, b'versionCode')
              + _ld(3, build.encode()) + source + _vi(5, 0x0101021b)
              + compiled)
        + name + (name if twice else b'')
        + _ld(4, _ld(2, b'package') + _ld(3, b'com.example.app') + source)
        + _ld(4, _ld(2, b'platformBuildVersionCode') + _ld(3, b'960')
              + whole(960))
        + _ld(5, _ld(1, _ld(3, b'application')
                     + _ld(4, _ld(1, _ANDROID.encode())
                           + _ld(2, b'versionName') + _ld(3, b'9.9.9')))
              + _ld(3, _vi(1, 30)))
    )
    return _ld(1, element) + _ld(3, _vi(1, 2) + _vi(2, 1))


def _plist(version, build, fmt=plistlib.FMT_XML):
    values = {'CFBundleIdentifier': 'com.example.app'}
    if version:
        values['CFBundleShortVersionString'] = version
    if build:
        values['CFBundleVersion'] = build
    return plistlib.dumps(values, fmt=fmt)


def _write_zip(path, members):
    """[members] is a dict, or a list of pairs when a name comes twice."""
    pairs = members.items() if isinstance(members, dict) else members
    with warnings.catch_warnings():
        warnings.simplefilter('ignore')  # « Duplicate name », on purpose
        with zipfile.ZipFile(path, 'w') as z:
            for name, data in pairs:
                z.writestr(name, data)


def stamp(path, version, build):
    """Set the two numbers inside an existing IPA or AAB; keep the rest."""
    kind = os.path.splitext(path)[1].lower()
    with zipfile.ZipFile(path) as z:
        members = {n: z.read(n) for n in z.namelist()}
    if kind == '.ipa':
        names = [n for n in members if _IPA_PLIST.match(n)]
        members[names[0] if names else 'Payload/Runner.app/Info.plist'] = (
            _plist(version, build))
    elif kind == '.aab':
        members[_MANIFEST] = _manifest(version, build)
    else:
        raise SystemExit(f'{path}: neither an .ipa nor an .aab')
    _write_zip(path, members)


def self_test():
    """Every verdict this script can give, on archives built here."""
    ipa = 'Payload/Runner.app/Info.plist'
    nested = _ld(1, _ld(3, b'manifest') + _attribute('package', 'x', '')
                 + _ld(5, _manifest('1.2.3', '45')))
    cases = [
        # (label, file name, members or raw bytes, accepted)
        ('IPA, the numbers asked for', 'a.ipa',
         {ipa: _plist('1.2.3', '45')}, True),
        ('IPA, a binary plist', 'b.ipa',
         {ipa: _plist('1.2.3', '45', plistlib.FMT_BINARY)}, True),
        ('IPA, another version', 'c.ipa', {ipa: _plist('1.2.4', '45')}, False),
        ('IPA, a longer version', 'd.ipa',
         {ipa: _plist('1.2.30', '45')}, False),
        ('IPA, another build', 'e.ipa', {ipa: _plist('1.2.3', '46')}, False),
        ('IPA, no version', 'f.ipa', {ipa: _plist('', '45')}, False),
        ('IPA, no build', 'g.ipa', {ipa: _plist('1.2.3', '')}, False),
        ('IPA, a build that is a number, not a string', 'h.ipa',
         {ipa: plistlib.dumps({'CFBundleShortVersionString': '1.2.3',
                               'CFBundleVersion': 45})}, False),
        ('IPA, no Info.plist', 'i.ipa', {'Payload/Runner.app/Runner': b'x'},
         False),
        ('IPA, only a framework carries the numbers', 'j.ipa',
         {'Payload/Runner.app/Frameworks/App.framework/Info.plist':
          _plist('1.2.3', '45')}, False),
        ('IPA, two apps', 'k.ipa',
         {ipa: _plist('1.2.3', '45'),
          'Payload/Other.app/Info.plist': _plist('1.2.3', '45')}, False),
        ('IPA, a plist that is not one', 'l.ipa', {ipa: b'plist'}, False),
        ('AAB, the numbers asked for', 'a.aab',
         {_MANIFEST: _manifest('1.2.3', '45')}, True),
        ('AAB, another version', 'b.aab',
         {_MANIFEST: _manifest('1.2.4', '45')}, False),
        ('AAB, another build', 'c.aab',
         {_MANIFEST: _manifest('1.2.3', '46')}, False),
        ('AAB, no versionName', 'd.aab',
         {_MANIFEST: _manifest('', '45')}, False),
        ('AAB, no versionCode', 'e.aab',
         {_MANIFEST: _manifest('1.2.3', '')}, False),
        ('AAB, the numbers outside the android namespace', 'f.aab',
         {_MANIFEST: _manifest('1.2.3', '45', namespace='')}, False),
        ('AAB, the numbers on a nested element only', 'g.aab',
         {_MANIFEST: nested}, False),
        ('AAB, a root that is not <manifest>', 'h.aab',
         {_MANIFEST: _manifest('1.2.3', '45', root='application')}, False),
        ('AAB, a text manifest', 'i.aab',
         {_MANIFEST: b'<manifest android:versionName="1.2.3" '
                     b'android:versionCode="45"/>'}, False),
        ('AAB, a truncated manifest', 'j.aab',
         {_MANIFEST: _manifest('1.2.3', '45')[:-3]}, False),
        ('AAB, no manifest', 'k.aab', {'base/dex/classes.dex': b'x'}, False),
        ('AAB, a manifest shaped like a real one', 'l.aab',
         {_MANIFEST: _real_manifest('1.2.3', '45')}, True),
        ('AAB, real shape, another version', 'o.aab',
         {_MANIFEST: _real_manifest('1.2.4', '45')}, False),
        ('AAB, the compiled versionCode says another number', 'q.aab',
         {_MANIFEST: _real_manifest('1.2.3', '45',
                                    compiled=_ld(6, _ld(7, _vi(6, 46))))},
         False),
        ('AAB, a versionCode compiled as text', 'r.aab',
         {_MANIFEST: _real_manifest('1.2.3', '45',
                                    compiled=_ld(6, _ld(2, _ld(1, b'45'))))},
         False),
        ('AAB, two android:versionName', 't.aab',
         {_MANIFEST: _real_manifest('1.2.3', '45', twice=True)}, False),
        ('AAB, two manifests, the right one last', 'u.aab',
         [(_MANIFEST, _manifest('1.2.4', '45')),
          (_MANIFEST, _manifest('1.2.3', '45'))], False),
        ('IPA, the app\'s plist twice, the right one last', 'v.ipa',
         [(ipa, _plist('1.2.4', '45')), (ipa, _plist('1.2.3', '45'))],
         False),
        ('not an archive', 'm.ipa', b'not a zip', False),
        ('another kind of file', 'n.apk',
         {_MANIFEST: _manifest('1.2.3', '45')}, False),
    ]
    failures = 0
    with tempfile.TemporaryDirectory() as folder:
        for label, name, content, accepted in cases:
            path = os.path.join(folder, name)
            if isinstance(content, bytes):
                with open(path, 'wb') as f:
                    f.write(content)
            else:
                _write_zip(path, content)
            try:
                verify(path, '1.2.3', '45')
                verdict = True
            except Refused:
                verdict = False
            if verdict != accepted:
                failures += 1
                print(f'self-test: WRONG, {label}: accepted={verdict}',
                      file=sys.stderr)
        # A file that is not there, and --stamp: what it writes is read back.
        total = len(cases) + 5
        try:
            verify(os.path.join(folder, 'absent.ipa'), '1.2.3', '45')
            failures += 1
            print('self-test: WRONG, a missing file was accepted',
                  file=sys.stderr)
        except Refused:
            pass
        for name in ('s.ipa', 's.aab'):
            path = os.path.join(folder, name)
            _write_zip(path, {'kept/entry': b'kept'})
            stamp(path, '7.8.9', '12')
            with zipfile.ZipFile(path) as z:
                kept = z.read('kept/entry') == b'kept'
            for wanted, accepted in (('7.8.9', True), ('7.8.8', False)):
                try:
                    verify(path, wanted, '12')
                    verdict = True
                except Refused:
                    verdict = False
                if verdict != accepted or not kept:
                    failures += 1
                    print(f'self-test: WRONG, --stamp on {name} read back as '
                          f'{wanted}: accepted={verdict}, kept={kept}',
                          file=sys.stderr)
    if failures:
        print(f'self-test: {failures} of {total} verdicts WRONG',
              file=sys.stderr)
        return 1
    print(f'self-test: {total} of {total} verdicts as expected')
    return 0


def main(argv):
    if argv == ['--self-test']:
        return self_test()
    if len(argv) == 4 and argv[0] == '--stamp':
        stamp(argv[1], argv[2], argv[3])
        return 0
    if len(argv) != 3 or argv[0].startswith('-') or not argv[1] or not argv[2]:
        print('\n\n'.join(__doc__.strip().split('\n\n')[:2]), file=sys.stderr)
        return 2
    try:
        line = verify(argv[0], argv[1], argv[2])
    except Refused as e:
        print(f'::error:: REFUSED {e}', file=sys.stderr)
        return 1
    print(f'  ok {line}')
    print(f'Store version gate: {argv[0]} carries the numbers it was built '
          'for.')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
