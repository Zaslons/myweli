#!/usr/bin/env python3
"""Refuse an Android app whose data the system may copy.

    python3 -I tool/verify_android_backup.py <app.apk | app.aab>

Android keeps a copy of an app that says nothing, on the person's Google
account, and puts it back at the next install; it can also copy an app from an
old phone to a new one. For our two apps the copy does harm: the session comes
back without its key, and « already asked » notes keep a new install from
asking about notifications (docs/design/android-backup-off.md, B0.30,
decisions 485 to 488).

This reads the BUILT app, so it also sees what a library's manifest adds, and
accepts only:

  * `allowBackup` present and false, no `fullBackupContent`, no `backupAgent`;
  * `dataExtractionRules` present, and the file it names inside the app: since
    Android 12, a copy from phone to phone ignores `allowBackup` and reads
    these rules;
  * in that file, the sections `cloud-backup` and `device-transfer`, each
    excluding all nine places Android knows, whole, and nothing else. A section
    left out means « copy everything »; « root » does not cover the others.

Google's aapt2 does the reading. It is looked for in $ANDROID_HOME, then
$ANDROID_SDK_ROOT, then the `sdk.dir` Flutter writes in
mobile/android/local.properties at each build: the release Mac sets neither
variable. A store bundle (AAB) holds the same files in another order, so its
base module is first put back in an APK's order, in a temporary file.

Exit 1 = refused; exit 2 = nothing to judge, which is never a pass. Runs in CI
on the client's release APK, and in tool/release_build.sh on either app's
bundle. Guarded by backend/test/infra/android_backup_test.dart.
"""

import os
import re
import subprocess
import sys
import tempfile
import zipfile

_APPS = ('com.myweli.app', 'com.myweli.pro')
_ANDROID = 'http://schemas.android.com/apk/res/android'
_SECTIONS = ('cloud-backup', 'device-transfer')
_PLACES = ('root', 'file', 'database', 'sharedpref', 'external',
           'device_root', 'device_file', 'device_database',
           'device_sharedpref')

_ELEMENT = re.compile(r'^( *)E: (\S+) \(line=\d+\)$')
# `A: <namespace>:<name>(<id>)=<value> (Raw: "<text>")`; an attribute without a
# namespace has no prefix, one that is not Android's has no id, and an APK
# keeps the raw text for strings only.
_ATTRIBUTE = re.compile(
    r'^ *A: (?:(http\S+):)?([\w.-]+)(?:\(0x[0-9a-f]+\))?=(.*?)(?: \(Raw: ".*"\))?$')
_RESOURCE = re.compile(r'^ *resource (0x[0-9a-f]+) (\S+)')
_FILE = re.compile(r'^ *\([^)]*\) \(file\) (\S+)')


class NothingToJudge(Exception):
    """No verdict can be given."""


class Element:
    def __init__(self, name):
        self.name = name
        self.attributes = {}
        self.children = []


def find_aapt2():
    here = os.path.dirname(os.path.abspath(__file__))
    sdks = [os.environ.get('ANDROID_HOME'), os.environ.get('ANDROID_SDK_ROOT')]
    properties = os.path.join(here, '..', 'mobile', 'android', 'local.properties')
    if os.path.isfile(properties):
        with open(properties, encoding='utf-8') as f:
            for line in f:
                if line.startswith('sdk.dir='):
                    sdks.append(line[len('sdk.dir='):].strip())
    for sdk in filter(None, sdks):
        tools = os.path.join(sdk, 'build-tools')
        if not os.path.isdir(tools):
            continue
        versions = sorted(os.listdir(tools), reverse=True,
                          key=lambda v: [int(n) for n in re.findall(r'\d+', v)])
        for version in versions:
            aapt2 = os.path.join(tools, version, 'aapt2')
            if os.access(aapt2, os.X_OK):
                return aapt2
    raise NothingToJudge('no aapt2: not under $ANDROID_HOME, $ANDROID_SDK_ROOT, '
                         'nor the sdk.dir of mobile/android/local.properties')


def readable(path, folder):
    """`path`, or its base module in an APK's order when it is a bundle."""
    try:
        with zipfile.ZipFile(path) as app:
            names = app.namelist()
            if 'AndroidManifest.xml' in names:
                return path
            if 'base/manifest/AndroidManifest.xml' not in names:
                raise NothingToJudge(f'{path} is neither an APK nor a bundle')
            apk = os.path.join(folder, 'base.apk')
            with zipfile.ZipFile(apk, 'w') as out:
                for name in names:
                    if name == 'base/manifest/AndroidManifest.xml':
                        out.writestr('AndroidManifest.xml', app.read(name))
                    elif name == 'base/resources.pb':
                        out.writestr('resources.pb', app.read(name))
                    elif name.startswith('base/res/') and not name.endswith('/'):
                        out.writestr(name[len('base/'):], app.read(name))
            return apk
    except (OSError, zipfile.BadZipFile) as e:
        raise NothingToJudge(f'cannot open {path}: {e}') from e


def dump(aapt2, *args):
    r = subprocess.run([aapt2, 'dump', *args], stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE, check=False)
    if r.returncode != 0:
        why = r.stderr.decode('utf-8', 'replace').strip()
        raise NothingToJudge(f'aapt2 dump {args[0]} failed: {why}')
    return r.stdout.decode('utf-8', 'replace').splitlines()


def tree(lines, what):
    """The root element of an `aapt2 dump xmltree`."""
    root = None
    open_ = []  # (indentation, element), outermost first
    for line in lines:
        element = _ELEMENT.match(line)
        if element:
            indent, new = len(element.group(1)), Element(element.group(2))
            while open_ and open_[-1][0] >= indent:
                open_.pop()
            if open_:
                open_[-1][1].children.append(new)
            elif root is None:
                root = new
            else:
                raise NothingToJudge(f'{what}: two root elements')
            open_.append((indent, new))
            continue
        attribute = _ATTRIBUTE.match(line)
        if attribute and open_:
            space, name, value = attribute.groups()
            key = f'android:{name}' if space == _ANDROID else name
            if len(value) > 1 and value[0] == value[-1] == '"':
                value = value[1:-1]
            open_[-1][1].attributes[key] = value
    if root is None:
        raise NothingToJudge(f'{what}: aapt2 printed no element')
    return root


def rules_files(resources, reference):
    """Every file behind `@0x7f…` (an APK) or `@xml/…` (a bundle).

    Every one: a second copy for a newer Android (`xml-v35/`) is the one that
    phone would read.
    """
    wanted = reference.lstrip('@')
    files = []
    inside = False
    for line in resources:
        resource = _RESOURCE.match(line)
        if resource:
            inside = wanted in resource.groups()
        elif inside:
            entry = _FILE.match(line)
            if entry:
                files.append(entry.group(1))
            elif line.lstrip().startswith('('):
                raise NothingToJudge(f'{reference} is not a file: {line.strip()}')
            else:
                inside = False
    return files


def judge_rules(root, where):
    faults = []
    if root.name != 'data-extraction-rules':
        return [f'{where} is a <{root.name}>, not <data-extraction-rules>']
    names = [section.name for section in root.children]
    for name in names:
        if name not in _SECTIONS:
            faults.append(f'{where} has a section nobody decided on: <{name}>')
    for name in _SECTIONS:
        if names.count(name) == 0:
            faults.append(f'{where} has no <{name}>: Android then copies everything')
        elif names.count(name) > 1:
            faults.append(f'{where} has <{name}> {names.count(name)} times')
    for section in root.children:
        if section.name not in _SECTIONS:
            continue
        whole = set()
        for rule in section.children:
            if rule.name != 'exclude':
                faults.append(f'{where}, <{section.name}>: <{rule.name}> '
                              f'{rule.attributes.get("domain")} is not an exclusion')
            elif rule.attributes.get('path') == '.':
                whole.add(rule.attributes.get('domain'))
        missing = [place for place in _PLACES if place not in whole]
        if missing:
            faults.append(f'{where}, <{section.name}> leaves in the copy: '
                          + ', '.join(missing))
    return faults


def judge(path):
    """(package, faults) of the app at `path`."""
    aapt2 = find_aapt2()
    with tempfile.TemporaryDirectory() as folder:
        app = readable(path, folder)
        manifest = tree(dump(aapt2, 'xmltree', '--file', 'AndroidManifest.xml', app),
                        'the manifest')
        package = manifest.attributes.get('package')
        if manifest.name != 'manifest' or package not in _APPS:
            raise NothingToJudge(f'not a MyWeli app (package « {package} »)')
        applications = [e for e in manifest.children if e.name == 'application']
        if len(applications) != 1:
            raise NothingToJudge(f'{len(applications)} <application> elements')
        said = applications[0].attributes

        faults = []
        backup = said.get('android:allowBackup')
        if backup is None:
            faults.append('allowBackup is not there: Android takes that as a yes')
        elif backup != 'false':
            faults.append(f'allowBackup is « {backup} », not false')
        for name in ('fullBackupContent', 'backupAgent'):
            if f'android:{name}' in said:
                faults.append(f'{name} is there: nobody decided on it')

        reference = said.get('android:dataExtractionRules')
        if reference is None:
            faults.append('dataExtractionRules is not there: since Android 12, a '
                          'copy from phone to phone takes everything')
        else:
            files = rules_files(dump(aapt2, 'resources', app), reference)
            if not files:
                faults.append(f'dataExtractionRules names {reference}, which is '
                              'not in the app')
            for file in files:
                rules = tree(dump(aapt2, 'xmltree', '--file', file, app), file)
                faults.extend(judge_rules(rules, file))
        return package, faults


def main(argv):
    if len(argv) != 1 or argv[0].startswith('-'):
        print('usage: verify_android_backup.py <app.apk | app.aab>', file=sys.stderr)
        return 2
    try:
        package, faults = judge(argv[0])
    except NothingToJudge as e:
        print(f'::error::verify_android_backup: nothing to judge: {e}',
              file=sys.stderr)
        return 2
    for fault in faults:
        print(f'::error::{package}: {fault}', file=sys.stderr)
    if faults:
        print(f'{package} REFUSED: Android may copy its data '
              '(docs/design/android-backup-off.md).', file=sys.stderr)
        return 1
    print(f'OK: {package} lets Android copy nothing, to Google or to another phone.')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
