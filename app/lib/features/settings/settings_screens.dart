import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/location/location_engine.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../ui/components.dart';
import '../../ui/format.dart';

Future<void> _saveSettings(WidgetRef ref, Json settings) async {
  await ref.read(repoProvider).updateMe(settings: settings);
  ref.invalidate(meProvider);
}

/// Prompts for a single text value in an iOS alert.
Future<String?> _prompt(BuildContext context, {required String title, String? message, String? initial, bool secure = false, TextInputType? keyboard, String action = 'Save'}) {
  final c = TextEditingController(text: initial);
  return showCupertinoDialog<String>(
    context: context,
    builder: (d) => CupertinoAlertDialog(
      title: Text(title),
      content: Column(children: [
        if (message != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(message)),
        const SizedBox(height: KSpace.sm),
        CupertinoTextField(controller: c, autofocus: true, obscureText: secure, keyboardType: keyboard),
      ]),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(d, c.text), child: Text(action)),
      ],
    ),
  );
}

// ------------------------------------------------------------------ root

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    final circles = ref.watch(circlesProvider).value ?? const <CircleSummary>[];
    return KPage(
      title: 'Settings',
      children: [
        if (me != null)
          KSection(children: [
            KRow(
              leading: KAvatar(initials: me.firstName[0] + (me.lastName.isNotEmpty ? me.lastName[0] : ''), color: me.avatarColor, size: 56),
              title: me.fullName,
              subtitle: '${me.email}\n${me.tier.name[0].toUpperCase()}${me.tier.name.substring(1)} plan',
              onTap: () => context.push('/settings/account'),
            ),
          ]),
        KSection(header: 'Circles', children: [
          for (final c in circles)
            KRow(icon: CupertinoIcons.person_3_fill, title: c.name, value: '${c.memberCount}', onTap: () => context.push('/circles/${c.id}/settings')),
          KRow(icon: CupertinoIcons.add, iconColor: CupertinoColors.systemGreen, title: 'Create or Join a Circle', onTap: () => context.push('/circles/setup')),
        ]),
        KSection(children: [
          KRow(icon: CupertinoIcons.location_fill, iconColor: CupertinoColors.systemBlue, title: 'Location Sharing', onTap: () => context.push('/settings/sharing')),
          KRow(icon: CupertinoIcons.bell_fill, iconColor: CupertinoColors.systemRed, title: 'Notifications', onTap: () => context.push('/settings/notifications')),
          KRow(icon: CupertinoIcons.lock_fill, iconColor: CupertinoColors.systemGrey, title: 'Privacy & Security', onTap: () => context.push('/settings/privacy')),
          KRow(icon: CupertinoIcons.heart_fill, iconColor: CupertinoColors.systemPink, title: 'Emergency Contacts', onTap: () => context.push('/settings/emergency-contacts')),
        ]),
        KSection(children: [
          KRow(
            title: 'Sign Out',
            destructive: true,
            chevron: false,
            onTap: () async {
              if (await confirmK(context, title: 'Sign out?', message: 'Your circles will stop seeing your location on this phone.', action: 'Sign Out', destructive: true)) {
                await ref.read(authProvider.notifier).signOut();
              }
            },
          ),
        ]),
        Center(child: Text('Kinship 0.1.0', style: KText.footnote.tertiaryIn(context))),
      ],
    );
  }
}

// ------------------------------------------------------------------ account

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    if (me == null) return const CupertinoPageScaffold(child: KLoading());
    final repo = ref.read(repoProvider);
    return KPage(
      title: 'Account',
      previousPageTitle: 'Settings',
      children: [
        Center(child: KAvatar(initials: me.firstName[0] + (me.lastName.isNotEmpty ? me.lastName[0] : ''), color: me.avatarColor, size: 88)),
        const SizedBox(height: KSpace.sm),
        Center(
          child: Wrap(spacing: 10, children: [
            for (final c in KColors.avatarPalette)
              GestureDetector(
                onTap: () => runK(context, () async {
                  await repo.updateMe(avatarColor: '#${c.toARGB32().toRadixString(16).substring(2).toUpperCase()}');
                  ref.invalidate(meProvider);
                }),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: c.toARGB32() == me.avatarColor.toARGB32() ? KColors.label.resolveFrom(context) : const Color(0x00000000), width: 2)),
                ),
              ),
          ]),
        ),
        const SizedBox(height: KSpace.lg),
        KSection(children: [
          KRow(title: 'First Name', value: me.firstName, onTap: () async {
            final v = await _prompt(context, title: 'First Name', initial: me.firstName);
            if (v != null && v.trim().isNotEmpty && context.mounted) {
              await runK(context, () async {
                await repo.updateMe(firstName: v.trim());
                ref.invalidate(meProvider);
              });
            }
          }),
          KRow(title: 'Last Name', value: me.lastName, onTap: () async {
            final v = await _prompt(context, title: 'Last Name', initial: me.lastName);
            if (v != null && context.mounted) {
              await runK(context, () async {
                await repo.updateMe(lastName: v.trim());
                ref.invalidate(meProvider);
              });
            }
          }),
          KRow(title: 'Email', value: me.email, chevron: false),
          KRow(
            title: 'Phone',
            value: me.phone == null ? 'Add' : (me.phoneVerified ? me.phone : '${me.phone} (unverified)'),
            onTap: () => _verifyPhone(context, ref),
          ),
        ]),
        KSection(header: 'Units', children: [
          KRow(
            title: 'Distance & Speed',
            value: me.settings['units'] == 'imperial' ? 'Miles' : 'Kilometers',
            onTap: () => runK(context, () => _saveSettings(ref, {'units': me.settings['units'] == 'imperial' ? 'metric' : 'imperial'})),
          ),
        ]),
      ],
    );
  }

  Future<void> _verifyPhone(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(repoProvider);
    final phone = await _prompt(context, title: 'Phone Number', message: 'Use international format, e.g. +14155550123', keyboard: TextInputType.phone, action: 'Send Code');
    if (phone == null || phone.trim().isEmpty || !context.mounted) return;
    if (!await runK(context, () => repo.startPhoneVerification(phone.trim()))) return;
    if (!context.mounted) return;
    final code = await _prompt(context, title: 'Enter Code', message: 'We texted a 6-digit code to $phone', keyboard: TextInputType.number, action: 'Verify');
    if (code == null || !context.mounted) return;
    await runK(context, () async {
      await repo.verifyPhone(phone.trim(), code.trim());
      ref.invalidate(meProvider);
    }, success: 'Phone verified');
  }
}

// ------------------------------------------------------------------ location sharing

final _permissionProvider = FutureProvider<LocationPermissionState>((ref) => ref.watch(locationEngineProvider).permissionState());

class LocationSharingScreen extends ConsumerWidget {
  const LocationSharingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final circles = ref.watch(circlesProvider).value ?? const <CircleSummary>[];
    final permission = ref.watch(_permissionProvider).value;
    final me = ref.watch(meProvider).value;
    return KPage(
      title: 'Location Sharing',
      previousPageTitle: 'Settings',
      children: [
        KSection(
          header: 'This phone',
          footer: permission == LocationPermissionState.granted
              ? 'Location is set to Always. Arrival alerts and SOS work in the background.'
              : 'Set location access to "Always" so your circle stays up to date when Kinship is closed.',
          children: [
            KRow(
              icon: CupertinoIcons.location_fill,
              iconColor: CupertinoColors.systemBlue,
              title: 'Location Access',
              value: switch (permission) {
                LocationPermissionState.granted => 'Always',
                LocationPermissionState.foregroundOnly => 'While Using',
                LocationPermissionState.servicesOff => 'Services Off',
                null => '',
                _ => 'Off',
              },
              onTap: Geolocator.openAppSettings,
            ),
            KSwitchRow(
              title: 'Share Battery Level',
              icon: CupertinoIcons.battery_full,
              iconColor: CupertinoColors.systemGreen,
              value: me?.setting('shareBattery') ?? true,
              onChanged: (v) => runK(context, () => _saveSettings(ref, {'shareBattery': v})),
            ),
          ],
        ),
        KSection(
          header: 'Share with',
          footer: 'Pausing tells that circle you paused. You can also start a Bubble from a circle\'s settings to share only an approximate area.',
          children: [
            for (final c in circles)
              KSwitchRow(
                title: c.name,
                value: c.sharingEnabled,
                onChanged: (v) => runK(context, () async {
                  await ref.read(repoProvider).setSharing(c.id, v);
                  ref.invalidate(circlesProvider);
                  ref.invalidate(circleDetailProvider(c.id));
                }),
              ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ notifications

const _notificationKinds = {
  'place_arrived': 'Arrivals',
  'place_left': 'Departures',
  'message': 'Messages',
  'checkin': 'Check-ins',
  'low_battery': 'Low battery',
  'sharing_changed': 'Sharing paused or resumed',
  'circle_join': 'New circle members',
};

class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    final muted = ((me?.settings['mutedKinds'] as List?) ?? const []).cast<String>().toSet();
    return KPage(
      title: 'Notifications',
      previousPageTitle: 'Settings',
      children: [
        KSection(
          header: 'Push notifications',
          footer: 'Help alerts and crash alerts are always delivered and can break through Do Not Disturb.',
          children: [
            for (final e in _notificationKinds.entries)
              KSwitchRow(
                title: e.value,
                value: !muted.contains(e.key),
                onChanged: (on) {
                  final next = {...muted};
                  on ? next.remove(e.key) : next.add(e.key);
                  runK(context, () => _saveSettings(ref, {'mutedKinds': next.toList()}));
                },
              ),
          ],
        ),
        KSection(children: [
          KRow(title: 'Notification History', icon: CupertinoIcons.clock_fill, iconColor: CupertinoColors.systemGrey, onTap: () => context.push('/notifications')),
        ]),
      ],
    );
  }
}

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});
  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    ref.read(repoProvider).markNotificationsRead().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(notificationsProvider);
    return KPage(
      title: 'Notifications',
      children: [
        list.when(
          loading: () => const SizedBox(height: 240, child: KLoading()),
          error: (e, _) => KErrorView(error: e, onRetry: () => ref.invalidate(notificationsProvider)),
          data: (items) => items.isEmpty
              ? const KEmptyState(icon: CupertinoIcons.bell, title: 'No notifications', message: 'Arrivals, messages and alerts from your circles show up here.')
              : KSection(children: [
                  for (final n in items)
                    KRow(
                      icon: switch (n.kind) {
                        'place_arrived' => CupertinoIcons.arrow_down_circle_fill,
                        'place_left' => CupertinoIcons.arrow_up_circle_fill,
                        'message' => CupertinoIcons.chat_bubble_fill,
                        'sos' || 'sos_cancelled' => CupertinoIcons.exclamationmark_triangle_fill,
                        'low_battery' => CupertinoIcons.battery_25_percent,
                        'checkin' => CupertinoIcons.checkmark_seal_fill,
                        _ => CupertinoIcons.bell_fill,
                      },
                      iconColor: n.kind.startsWith('sos') ? CupertinoColors.systemRed : null,
                      title: n.body,
                      subtitle: '${n.title} · ${timeAgo(n.createdAt)}',
                      chevron: false,
                    ),
                ]),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ privacy & security

class PrivacySecurityScreen extends ConsumerWidget {
  const PrivacySecurityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    final repo = ref.read(repoProvider);
    return KPage(
      title: 'Privacy & Security',
      previousPageTitle: 'Settings',
      children: [
        KSection(
          header: 'Security',
          footer: 'Your SOS PIN is needed to cancel a help alert, so no one else can cancel it for you.',
          children: [
            KSwitchRow(
              title: 'Lock with Face ID',
              icon: CupertinoIcons.lock_shield_fill,
              iconColor: CupertinoColors.systemGreen,
              value: me?.setting('appLock', fallback: false) ?? false,
              onChanged: (v) async {
                if (v && !await ref.read(appLockProvider).authenticate()) return;
                if (context.mounted) await runK(context, () => _saveSettings(ref, {'appLock': v}));
              },
            ),
            KRow(icon: CupertinoIcons.number_square_fill, iconColor: CupertinoColors.systemRed, title: me?.hasSosPin ?? false ? 'Change SOS PIN' : 'Set SOS PIN', onTap: () => _sosPin(context, ref)),
            KRow(icon: CupertinoIcons.padlock_solid, iconColor: CupertinoColors.systemGrey, title: 'Change Password', onTap: () => _changePassword(context, ref)),
            KRow(icon: CupertinoIcons.device_phone_portrait, iconColor: CupertinoColors.systemBlue, title: 'Signed-In Devices', onTap: () => context.push('/settings/devices')),
          ],
        ),
        KSection(
          header: 'Your data',
          footer: 'Locations, places, addresses and messages are encrypted on our servers. Location history is deleted automatically after your plan\'s history window. We never sell your data.',
          children: [
            KRow(
              icon: CupertinoIcons.square_arrow_down_fill,
              iconColor: CupertinoColors.systemIndigo,
              title: 'Download My Data',
              onTap: () => runK(context, () async {
                final data = await repo.exportData();
                final file = File('${Directory.systemTemp.path}/kinship-export.json');
                await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
                await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: 'My Kinship data'));
                await file.delete().catchError((_) => file);
              }),
            ),
          ],
        ),
        KSection(children: [
          KRow(
            title: 'Delete Account',
            destructive: true,
            chevron: false,
            onTap: () async {
              if (!await confirmK(context, title: 'Delete your account?', message: 'This permanently deletes your location history, places you created, messages and contacts. Circles you admin are handed to another member.', action: 'Continue', destructive: true)) return;
              if (!context.mounted) return;
              final password = await _prompt(context, title: 'Confirm with password', secure: true, action: 'Delete');
              if (password == null || !context.mounted) return;
              final ok = await runK(context, () => repo.deleteAccount(password));
              if (ok) {
                await ref.read(sessionStoreProvider).clear();
                ref.read(authProvider.notifier).sessionEnded();
              }
            },
          ),
        ]),
      ],
    );
  }

  Future<void> _sosPin(BuildContext context, WidgetRef ref) async {
    final pin = await _prompt(context, title: 'SOS PIN', message: 'Choose 4 digits you will remember under stress.', secure: true, keyboard: TextInputType.number, action: 'Next');
    if (pin == null || !RegExp(r'^\d{4}$').hasMatch(pin) || !context.mounted) {
      if (pin != null && context.mounted) await showKAlert(context, title: 'Use 4 digits');
      return;
    }
    final password = await _prompt(context, title: 'Confirm with password', secure: true);
    if (password == null || !context.mounted) return;
    await runK(context, () async {
      await ref.read(repoProvider).setSosPin(pin, password);
      ref.invalidate(meProvider);
    }, success: 'SOS PIN saved');
  }

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final current = await _prompt(context, title: 'Current Password', secure: true, action: 'Next');
    if (current == null || !context.mounted) return;
    final next = await _prompt(context, title: 'New Password', message: 'At least 10 characters. Other devices will be signed out.', secure: true);
    if (next == null || !context.mounted) return;
    await runK(context, () => ref.read(repoProvider).changePassword(current, next), success: 'Password changed');
  }
}

class DevicesScreen extends ConsumerWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(sessionsProvider);
    return KPage(
      title: 'Devices',
      previousPageTitle: 'Privacy',
      children: [
        sessions.when(
          loading: () => const SizedBox(height: 200, child: KLoading()),
          error: (e, _) => KErrorView(error: e, onRetry: () => ref.invalidate(sessionsProvider)),
          data: (list) => KSection(
            footer: 'If you do not recognize a device, sign it out and change your password.',
            children: [
              for (final s in list)
                KRow(
                  icon: s.platform == 'android' ? CupertinoIcons.device_phone_portrait : CupertinoIcons.device_phone_portrait,
                  iconColor: s.current ? CupertinoColors.systemGreen : CupertinoColors.systemGrey,
                  title: s.deviceName.isEmpty ? 'Unknown device' : s.deviceName,
                  subtitle: s.current ? 'This phone' : 'Last active ${timeAgo(s.lastUsedAt).toLowerCase()}',
                  chevron: false,
                  trailing: s.current
                      ? null
                      : CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () => runK(context, () async {
                            await ref.read(repoProvider).revokeSession(s.id);
                            ref.invalidate(sessionsProvider);
                          }, success: 'Signed out'),
                          child: Text('Sign Out', style: KText.subhead.copyWith(color: CupertinoColors.systemRed.resolveFrom(context))),
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ emergency contacts

class EmergencyContactsScreen extends ConsumerWidget {
  const EmergencyContactsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contacts = ref.watch(emergencyContactsProvider);
    return KPage(
      title: 'Emergency Contacts',
      previousPageTitle: 'Back',
      trailing: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => _add(context, ref), child: const Icon(CupertinoIcons.add)),
      children: [
        contacts.when(
          loading: () => const SizedBox(height: 200, child: KLoading()),
          error: (e, _) => KErrorView(error: e, onRetry: () => ref.invalidate(emergencyContactsProvider)),
          data: (list) => list.isEmpty
              ? KEmptyState(
                  icon: CupertinoIcons.heart_fill,
                  title: 'Add someone you trust',
                  message: 'When you send an SOS they get a text and email with your location, even if they do not use Kinship.',
                  action: KButton('Add Contact', expand: false, onPressed: () => _add(context, ref)),
                )
              : KSection(
                  footer: 'Up to 10 contacts.',
                  children: [
                    for (final c in list)
                      KRow(
                        icon: CupertinoIcons.person_fill,
                        iconColor: CupertinoColors.systemPink,
                        title: c.name,
                        subtitle: [c.phone, c.email].whereType<String>().join(' · '),
                        chevron: false,
                        trailing: CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () => runK(context, () async {
                            await ref.read(repoProvider).removeEmergencyContact(c.id);
                            ref.invalidate(emergencyContactsProvider);
                          }),
                          child: Icon(CupertinoIcons.minus_circle_fill, color: CupertinoColors.systemRed.resolveFrom(context)),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final name = await _prompt(context, title: 'Name', action: 'Next');
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    final phone = await _prompt(context, title: 'Mobile Number', message: 'International format, e.g. +14155550123. Leave empty to use email.', keyboard: TextInputType.phone, action: 'Next');
    if (phone == null || !context.mounted) return;
    String? email;
    if (phone.trim().isEmpty) {
      email = await _prompt(context, title: 'Email', keyboard: TextInputType.emailAddress);
      if (email == null || !context.mounted) return;
    }
    await runK(context, () async {
      await ref.read(repoProvider).addEmergencyContact(name.trim(), phone: phone.trim().isEmpty ? null : phone.trim(), email: email?.trim());
      ref.invalidate(emergencyContactsProvider);
    }, success: 'Contact added');
  }
}
