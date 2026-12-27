import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_dialog_helper.dart';

/// Prompts the user to select between password-protected `.sique.enc`
/// and unencrypted `.sique.json` backup formats.
Future<String?> showBackupFormatDialog(BuildContext context) {
  return showSiqueDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: context.sc.cardSurface,
      title: Text(
        'Choose Backup Format',
        style: TextStyle(color: context.sc.textPrimary),
      ),
      content: Text(
        'Choose a password-protected backup (Recommended) to keep your health data private, or save a plain unencrypted file.',
        style: TextStyle(fontSize: 13, color: context.sc.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop('plain'),
          child: const Text('Plain backup file'),
        ),
        ElevatedButton.icon(
          onPressed: () => Navigator.of(ctx).pop('encrypted'),
          icon: const Icon(Icons.lock_rounded, size: 16),
          label: const Text('Password-protected (Recommended)'),
          style: ElevatedButton.styleFrom(
            backgroundColor: context.sc.activeBlue,
            foregroundColor: context.sc.buttonText,
          ),
        ),
      ],
    ),
  );
}

/// Prompts the user for a backup encryption/decryption passphrase with
/// show/hide visibility toggles, whitespace checks, and an unrecoverable warning.
Future<String?> showBackupPassphraseDialog(
  BuildContext context, {
  required String title,
  required String hint,
  bool confirmPassword = false,
}) async {
  final passCtrl = TextEditingController();
  final confirmCtrl = TextEditingController();
  String? errorMsg;
  var obscurePrimary = true;
  var obscureConfirm = true;

  try {
    return await showSiqueDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: context.sc.cardSurface,
          title: Text(title, style: TextStyle(color: context.sc.textPrimary)),
          content: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const Key('backup_passphrase_input'),
                  controller: passCtrl,
                  obscureText: obscurePrimary,
                  autofocus: true,
                  inputFormatters: [LengthLimitingTextInputFormatter(128)],
                  style: TextStyle(color: context.sc.textPrimary),
                  decoration: InputDecoration(
                    labelText: hint,
                    labelStyle: TextStyle(color: context.sc.textSecondary),
                    suffixIcon: IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      tooltip: obscurePrimary
                          ? 'Show passphrase'
                          : 'Hide passphrase',
                      icon: Icon(
                        obscurePrimary
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: context.sc.textSecondary,
                      ),
                      onPressed: () => setDialogState(
                        () => obscurePrimary = !obscurePrimary,
                      ),
                    ),
                  ),
                ),
                if (confirmPassword) ...[
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('backup_passphrase_confirm_input'),
                    controller: confirmCtrl,
                    obscureText: obscureConfirm,
                    inputFormatters: [LengthLimitingTextInputFormatter(128)],
                    style: TextStyle(color: context.sc.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Confirm passphrase',
                      labelStyle: TextStyle(color: context.sc.textSecondary),
                      suffixIcon: IconButton(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        tooltip: obscureConfirm
                            ? 'Show confirm passphrase'
                            : 'Hide confirm passphrase',
                        icon: Icon(
                          obscureConfirm
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: context.sc.textSecondary,
                        ),
                        onPressed: () => setDialogState(
                          () => obscureConfirm = !obscureConfirm,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Save this passphrase somewhere safe. If forgotten, your backup cannot be recovered.',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.sc.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
                if (errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    errorMsg!,
                    style: TextStyle(fontSize: 12, color: context.sc.calories),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final p = passCtrl.text;
                if (!confirmPassword && p.trim().isEmpty) {
                  setDialogState(
                    () => errorMsg = 'Enter your backup passphrase.',
                  );
                  return;
                }
                if (confirmPassword && p != p.trim()) {
                  setDialogState(
                    () => errorMsg =
                        'Remove spaces at the start or end of your passphrase.',
                  );
                  return;
                }
                if (confirmPassword && p.trim().length < 8) {
                  setDialogState(
                    () =>
                        errorMsg = 'Passphrase must be at least 8 characters.',
                  );
                  return;
                }
                if (confirmPassword && p != confirmCtrl.text) {
                  setDialogState(() => errorMsg = 'Passphrases do not match.');
                  return;
                }
                Navigator.of(ctx).pop(p);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: context.sc.accent,
                foregroundColor: context.sc.buttonText,
              ),
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
  } finally {
    passCtrl.dispose();
    confirmCtrl.dispose();
  }
}

/// Pre-restore confirmation summarizing the backup's contents and warning that
/// current profile, settings, and matching-day water logs will be replaced.
Future<bool?> showBackupRestoreConfirmDialog(
  BuildContext context, {
  required int foodLogsCount,
  required int weightLogsCount,
  required int recipesCount,
  required int measurementsCount,
}) {
  return showSiqueDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: context.sc.cardSurface,
      title: Text(
        'Restore this backup?',
        style: TextStyle(color: context.sc.textPrimary),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Found in backup:',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: context.sc.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '• $foodLogsCount food logs\n'
            '• $weightLogsCount weigh-ins\n'
            '• $recipesCount recipes\n'
            '• $measurementsCount body measurements',
            style: TextStyle(
              fontSize: 13,
              color: context.sc.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Restoring will replace your current profile, settings, and matching-day water logs on this device and sync to your cloud account.',
            style: TextStyle(
              fontSize: 13,
              color: context.sc.textSecondary,
              height: 1.38,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('restore_backup_final_confirm_btn'),
          onPressed: () => Navigator.of(ctx).pop(true),
          style: ElevatedButton.styleFrom(
            backgroundColor: context.sc.activeBlue,
            foregroundColor: context.sc.buttonText,
          ),
          child: const Text('Restore Now'),
        ),
      ],
    ),
  );
}

/// Modal dialog allowing file picker selection or advanced backup text paste.
void showBackupRestoreDialog(
  BuildContext context, {
  required VoidCallback onPickFile,
  required ValueChanged<String> onRestoreText,
}) {
  final controller = TextEditingController();
  showSiqueDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: context.sc.cardSurface,
      title: Row(
        children: [
          Icon(Icons.restore_page_rounded, color: context.sc.activeBlue),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Restore from Backup',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.sc.textPrimary, fontSize: 18),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                key: const Key('choose_backup_file_btn'),
                icon: const Icon(Icons.file_open_rounded, size: 18),
                label: const Text('Choose Backup File'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: context.sc.activeBlue,
                  foregroundColor: context.sc.buttonText,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  onPickFile();
                },
              ),
              const SizedBox(height: 12),
              Theme(
                data: Theme.of(ctx).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 8),
                  title: Text(
                    'Advanced: Paste backup text',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.sc.textSecondary,
                    ),
                  ),
                  children: [
                    TextField(
                      key: const Key('restore_backup_json_input'),
                      controller: controller,
                      maxLines: 5,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        color: context.sc.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Paste backup text here',
                        hintStyle: TextStyle(color: context.sc.textMuted),
                        filled: true,
                        fillColor: context.sc.cardElevated,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: context.sc.cardBorder),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('restore_backup_confirm_btn'),
          style: ElevatedButton.styleFrom(
            backgroundColor: context.sc.buttonBackground,
            foregroundColor: context.sc.buttonText,
          ),
          onPressed: () {
            final text = controller.text.trim();
            Navigator.of(ctx).pop();
            if (text.isNotEmpty) {
              onRestoreText(text);
            }
          },
          child: const Text('Validate & Restore'),
        ),
      ],
    ),
  );
}

/// Modal dialog showing a truncated monospace preview of exported JSON/CSV data.
void showExportPreviewDialog(
  BuildContext context, {
  required String title,
  required String content,
}) {
  final preview = content.length > 2000
      ? '${content.substring(0, 2000)}\n... (truncated for preview)'
      : content;
  showSiqueDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: context.sc.cardSurface,
      title: Text(title, style: TextStyle(color: context.sc.textPrimary)),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Text(
            preview,
            style: TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              color: context.sc.textSecondary,
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
