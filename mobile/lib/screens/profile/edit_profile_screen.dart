import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:myweli/widgets/common/brand_loader.dart';
import 'package:provider/provider.dart';

import '../../core/auth/open_sign_in.dart';
import '../../core/auth/reload_on_sign_in.dart';
import '../../core/config/app_config.dart';
import '../../core/forms/field_errors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/phone_numbering.dart';
import '../../core/utils/pop_own_route.dart';
import '../../core/utils/validators.dart';
import '../../models/user.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_snack_bar.dart';
import '../../widgets/common/app_text_field.dart';
import '../../widgets/common/phone_number_field.dart';
import '../../widgets/common/screen_title.dart';
import '../../widgets/common/timed_cached_image.dart';
import '../../widgets/provider/image_picker_sheet.dart';
import '../../widgets/provider/mock_image_picker_sheet.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen>
    with ReloadOnSignIn<EditProfileScreen> {
  // A7/§14: the form's faults live here, not in a FormState. Declaration order
  // is the form's reading order — `firstErroredKey` walks it for the focus move.
  late final _errors = FieldErrors({
    'name': Validators.name,
    // Optional, as it always was here — A7's first pass made it required by
    // accident, which would have blocked a consumer with no number on file
    // from saving an unrelated edit.
    'phone': Validators.optionalPhoneNumber,
  });

  final _nameFocus = FocusNode();
  final _phoneFocus = FocusNode();
  late final _focusNodes = {'name': _nameFocus, 'phone': _phoneFocus};

  final _nameController = TextEditingController();
  // Contact phone (auth overhaul: unverified contact data, not the login),
  // normalized: '' once cleared — which `PATCH /me` reads as « clear it ».
  // The field used to emit `+225` for a cleared number, so it could not be
  // cleared at all (phone-national-length.md §2.3).
  String _phone = '';
  bool _prefilled = false;

  /// Bumped at each fill, so the phone field — which reads its
  /// `initialValue` once — is built again with the new number.
  int _filledFor = 0;

  void _fillFrom(AuthProvider auth) {
    final user = auth.user;
    if (user == null) return;
    _prefilled = true;
    _filledFor++;
    _nameController.text = user.name ?? '';
    _phone = PhoneNumbering.normalize(user.phoneNumber ?? '');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = Provider.of<AuthProvider>(context, listen: false);
    if (!_prefilled) _fillFrom(auth);
  }

  /// Someone signed in over this screen — from its signed-out state, or
  /// after a session ended here (consumer-signin-push.md §2.7). Since A3
  /// the screen is not built again, so without this it kept the previous
  /// account's name, e-mail and number, and « Enregistrer » would have sent
  /// them to the new account (the independent review of A3).
  @override
  void reloadForSignIn() =>
      setState(() => _fillFrom(context.read<AuthProvider>()));

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    _phoneFocus.dispose();
    super.dispose();
  }

  /// Whether this page is still for the person who asked. It outlives its
  /// account (consumer-account-scope.md §12.3): it can be the next person's —
  /// or nobody's, the session ended under the request, and the bar that says
  /// so holds the way back in: nothing is said over it.
  bool _stillHers(AuthProvider auth, int asked) =>
      auth.isAuthenticated && !auth.someoneElseSince(asked);

  Future<void> _pickAvatar(AuthProvider authProvider) async {
    // The MOCK picker was called unconditionally, alone among every upload
    // surface in the app — review photos, salon photos, the deposit proof and
    // before/after all branch here. In API mode it hands back an `asset:` path
    // the compressor cannot read, so the upload fails with « Image invalide »:
    // a second, independent reason this feature was dead, which fixing the
    // service wiring alone would not have touched.
    final String? source;
    if (AppConfig.useApiBackend) {
      source = await showImagePicker(context);
    } else {
      source = await showMockImagePicker(context);
    }
    if (source == null || !mounted) return;
    final asked = authProvider.person;
    final ok = await authProvider.uploadAvatar(source);
    if (!mounted || !_stillHers(authProvider, asked)) return;
    if (!ok) {
      AppSnackBar.show(
        context,
        authProvider.error ?? 'Échec de l’envoi',
        kind: SnackKind.error,
      );
    }
  }

  Future<void> _submit() async {
    // §14 rule 5: the button was never disabled, so pressing it has to answer.
    final ok = _errors.validate({
      'name': _nameController.text,
      'phone': _phone,
    });
    setState(() {});
    if (!ok) {
      focusFirstError(_errors, _focusNodes);
      return;
    }

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    // No address: it changes only by a code, on its own screen (B16.3,
    // decision 261) — `PATCH /me` refuses any other address than the stored
    // one, and this screen used to send its field's text on every save.
    final asked = authProvider.person;
    final success = await authProvider.updateUser(
      name: _nameController.text.trim(),
      phone: _phone,
    );

    if (!mounted || !_stillHers(authProvider, asked)) return;

    if (success) {
      popOwnRoute(context);
      AppSnackBar.show(context, 'Profil mis à jour', kind: SnackKind.success);
    } else if (authProvider.updateErrorCode == 'invalid_phone') {
      // The server's verdict on the NUMBER is the field's fault (§14 rules 1
      // and 3) — it used to be a bar reading « Numéro ou code invalide. », on
      // a screen with no code.
      setState(
        () => _errors.set('phone', 'Saisissez un numéro de téléphone valide.'),
      );
      focusFirstError(_errors, _focusNodes);
    } else {
      AppSnackBar.show(
        context,
        authProvider.error ?? 'Erreur lors de la mise à jour',
        kind: SnackKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const ScreenTitle('Modifier le profil')),
      body: Consumer<AuthProvider>(
        builder: (context, authProvider, _) {
          final user = authProvider.user;

          if (user == null) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Connectez-vous pour modifier votre profil',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppTheme.spacingL),
                  AppButton(
                    text: 'Se connecter',
                    // Over this screen, which then shows the form
                    // (consumer-signin-push.md §2.4).
                    onPressed: () => openSignIn(
                      GoRouter.of(context),
                      reason: SignInReason.profile,
                    ),
                    isFullWidth: false,
                  ),
                ],
              ),
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppTheme.spacingL),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppTheme.spacingM),
                Center(
                  child: Column(
                    children: [
                      Stack(
                        children: [
                          CircleAvatar(
                            radius: 44,
                            backgroundColor: AppColors.surface,
                            child: user.avatarUrl == null
                                ? const Icon(
                                    Icons.person_outline,
                                    size: AppTheme.iconL,
                                    color: AppColors.textSecondary,
                                  )
                                : ClipOval(
                                    child: TimedCachedImage(
                                      imageUrl: user.avatarUrl!,
                                      width: 88,
                                      height: 88,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                          ),
                          if (authProvider.isUploadingAvatar)
                            const Positioned.fill(
                              child: CircleAvatar(
                                radius: 44,
                                backgroundColor: Colors.black45,
                                child: SizedBox(
                                  width: 26,
                                  height: 26,
                                  child: BrandLoader(
                                    size: AppTheme.iconS,
                                    fast: true,
                                    onDark: true,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      TextButton(
                        onPressed: authProvider.isUploadingAvatar
                            ? null
                            : () => _pickAvatar(authProvider),
                        child: Text(
                          user.avatarUrl == null
                              ? 'Ajouter une photo'
                              : 'Changer la photo',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTheme.spacingS),
                AppTextField(
                  label: 'Nom',
                  hint: 'Votre nom',
                  controller: _nameController,
                  focusNode: _nameFocus,
                  errorText: _errors['name'],
                  // Rule 2: silent until it has errored once, live after.
                  onChanged: (v) =>
                      setState(() => _errors.revalidate('name', v)),
                ),
                const SizedBox(height: AppTheme.spacingM),
                _EmailRow(user: user),
                const SizedBox(height: AppTheme.spacingM),
                Text(
                  'Téléphone',
                  style: AppTextStyles.labelMedium.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingS),
                // Contact phone — editable since the auth overhaul (the
                // salon uses it to reach the client; verified later via SMS).
                PhoneNumberField(
                  key: ValueKey(_filledFor),
                  initialValue: _phone,
                  focusNode: _phoneFocus,
                  errorText: _errors['phone'],
                  onChanged: (e164) {
                    _phone = e164;
                    setState(() => _errors.revalidate('phone', e164));
                  },
                ),
                if (user.phoneNumber != null && !user.phoneVerified) ...[
                  const SizedBox(height: AppTheme.spacingS),
                  Text(
                    'Non vérifié',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textTertiary,
                    ),
                  ),
                ],
                const SizedBox(height: AppTheme.spacingXL),
                AppButton(
                  text: 'Enregistrer',
                  onPressed: authProvider.isLoading ? null : _submit,
                  isLoading: authProvider.isLoading,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The account's address, read-only here (B16.3 — account-email-change.md
/// §5.4): it signs the account in, so it changes only by a code, on « Changer
/// d’adresse e-mail ». « Modifier » is read with the row — one node, « Adresse
/// e-mail, awa@exemple.ci, Modifier » — so a screen reader never hears a bare
/// « Modifier » without what it modifies.
class _EmailRow extends StatelessWidget {
  const _EmailRow({required this.user});

  final User user;

  @override
  Widget build(BuildContext context) {
    final email = user.email;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One control, read as one: « Adresse e-mail, awa@exemple.ci,
        // Modifier ». The label sits ABOVE, full width, and « Modifier » goes
        // under the address only when the two cannot share a line: at 200 %
        // on 360 dp, beside it, the label broke inside « e-mail » and the
        // address on three lines (SYSTEM.md §13.3 — the control beside a
        // value moves first; seen in the first golden).
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Adresse e-mail',
                style: AppTextStyles.labelMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppTheme.spacingXS),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  // A long address breaks at its seams (§13.3), never where
                  // the line runs out (« awa.kone@exemple. » / « ci »); the
                  // marks are drawn, never heard.
                  Text(
                    email == null
                        ? 'Aucune adresse'
                        : Formatters.breakableEmail(email),
                    semanticsLabel: email,
                    style: AppTextStyles.bodyLarge.copyWith(
                      color: email == null
                          ? AppColors.textSecondary
                          : AppColors.textPrimary,
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.push('/profile/edit/email'),
                    child: const Text('Modifier'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (email != null && user.emailVerified) ...[
          const SizedBox(height: AppTheme.spacingXS),
          Text(
            'Vous pouvez aussi vous connecter avec un code envoyé à cette '
            'adresse.',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
        // Typed into an older build's profile, never proven: it signs nobody
        // in (decision 260) until a code proves it — « Vérifier ».
        if (email != null && !user.emailVerified)
          MergeSemantics(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppTheme.spacingS,
              children: [
                Text(
                  'Non vérifiée',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textTertiary,
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      context.push('/profile/edit/email?verifier=1'),
                  child: const Text('Vérifier'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
