package app.squadspeak;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.provider.Settings;
import android.util.Log;

/** Android notification transport. The shared Qt controller owns opt-in and events. */
public final class Notifications {
    private static final String CHANNEL = "events";

    /** Returns 1 for enabled, 0 for denied, 2 for an absent channel, -1 for failure.
     * Creates the system channel only when the user explicitly enables notifications.
     */
    public static int access(final Context context, final boolean create, final String label) {
        try {
            final NotificationManager manager = context.getSystemService(NotificationManager.class);
            if (manager == null) return -1;
            if (Build.VERSION.SDK_INT >= 26 && create) {
                final NotificationChannel channel = new NotificationChannel(CHANNEL, label, NotificationManager.IMPORTANCE_DEFAULT);
                channel.setSound(null, null);
                channel.enableVibration(false);
                manager.createNotificationChannel(channel);
            }
            if (!manager.areNotificationsEnabled()) return 0;
            if (Build.VERSION.SDK_INT >= 26) {
                final NotificationChannel channel = manager.getNotificationChannel(CHANNEL);
                if (channel == null) return 2;
                if (channel.getImportance() == NotificationManager.IMPORTANCE_NONE) return 0;
            }
            return 1;
        } catch (RuntimeException error) {
            Log.w("SquadSpeak", "Notification authorization failed", error);
            return -1;
        }
    }

    /** Opens the application's notification settings, returning false if unavailable. */
    public static boolean openSettings(final Context context) {
        try {
            final Intent intent = new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.getPackageName())
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            if (Build.VERSION.SDK_INT < 26) {
                intent.setAction("android.settings.APP_NOTIFICATION_SETTINGS")
                    .putExtra("app_package", context.getPackageName())
                    .putExtra("app_uid", context.getApplicationInfo().uid);
            }
            context.startActivity(intent);
            return true;
        } catch (RuntimeException error) {
            Log.w("SquadSpeak", "Notification settings unavailable", error);
            return false;
        }
    }

    /** Posts literal text through the existing notification channel, never bypassing denial. */
    public static void show(final Context context, final String id, final String title, final String body) {
        if (access(context, false, "") != 1) return;
        try {
            final NotificationManager manager = context.getSystemService(NotificationManager.class);
            final Notification.Builder builder = Build.VERSION.SDK_INT >= 26
                ? new Notification.Builder(context, CHANNEL) : new Notification.Builder(context);
            builder.setSmallIcon(context.getResources().getIdentifier("notification", "drawable", context.getPackageName()))
                .setContentTitle(title).setContentText(body)
                .setStyle(new Notification.BigTextStyle().bigText(body))
                .setAutoCancel(true).setOnlyAlertOnce(true).setSound(null)
                .setVisibility(Notification.VISIBILITY_PRIVATE);
            final Intent launch = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
            if (launch != null) builder.setContentIntent(PendingIntent.getActivity(context, 0, launch,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
            manager.notify(id, 0, builder.build());
        } catch (RuntimeException error) {
            Log.w("SquadSpeak", "Notification delivery failed", error);
        }
    }
}
