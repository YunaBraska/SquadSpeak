package app.squadspeak;

import android.Manifest;
import android.app.AlertDialog;
import android.content.pm.PackageManager;
import android.net.wifi.WifiManager;
import android.os.Handler;
import android.os.Looper;
import android.system.ErrnoException;
import android.system.Os;
import android.view.WindowManager;
import android.widget.Toast;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.WindowInsets;
import org.qtproject.qt.android.bindings.QtActivity;

/** Keeps the Qt surface inside the usable area of edge-to-edge Android windows. */
public final class Activity extends QtActivity {
    private static final int REQUEST_WIFI = 0x5746;
    private WifiManager.LocalOnlyHotspotReservation hotspot;
    private WifiManager.LocalOnlyHotspotCallback pending;
    private AlertDialog wifiDialog;
    private String wifiLabel;
    private String stopLabel;

    // Run only from the host's explicit Wi-Fi action. Credentials never enter the room protocol.
    public void nearbyNetwork(final String label, final String stop) {
        runOnUiThread(() -> {
            if (isFinishing() || isDestroyed() || (pending != null && hotspot == null) || Build.VERSION.SDK_INT < 33) return;
            wifiLabel = label;
            stopLabel = stop;
            if (hotspot != null) {
                showWifi();
            } else if (checkSelfPermission(Manifest.permission.NEARBY_WIFI_DEVICES) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[]{Manifest.permission.NEARBY_WIFI_DEVICES}, REQUEST_WIFI);
            } else {
                startWifi();
            }
        });
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(code, permissions, results);
        if (code != REQUEST_WIFI || isFinishing() || isDestroyed() || wifiLabel == null) return;
        if (results.length == 1 && results[0] == PackageManager.PERMISSION_GRANTED) startWifi();
        else unavailable();
    }

    private void startWifi() {
        if (pending != null || hotspot != null) return;
        final WifiManager wifi = getApplicationContext().getSystemService(WifiManager.class);
        if (wifi == null) { unavailable(); return; }
        pending = new WifiManager.LocalOnlyHotspotCallback() {
            @Override
            public void onStarted(WifiManager.LocalOnlyHotspotReservation reservation) {
                if (pending != this || isFinishing() || isDestroyed()) { reservation.close(); return; }
                hotspot = reservation;
                showWifi();
            }

            @Override public void onStopped() { if (pending == this) closeWifi(); }
            @Override public void onFailed(int reason) {
                if (pending != this) return;
                closeWifi();
                unavailable();
            }
        };
        try {
            wifi.startLocalOnlyHotspot(pending, new Handler(Looper.getMainLooper()));
        } catch (IllegalStateException | SecurityException | UnsupportedOperationException e) {
            closeWifi();
            unavailable();
        }
    }

    private void showWifi() {
        if (wifiDialog != null && wifiDialog.isShowing()) return;
        final var config = hotspot.getSoftApConfiguration();
        if (config.getWifiSsid() == null || config.getPassphrase() == null) {
            closeWifi();
            unavailable();
            return;
        }
        final String ssid = new String(config.getWifiSsid().getBytes(), java.nio.charset.StandardCharsets.UTF_8);
        if (ssid.isEmpty()) { closeWifi(); unavailable(); return; }
        wifiDialog = new AlertDialog.Builder(this)
            .setTitle("Wi-Fi  ·  " + wifiLabel)
            .setMessage(ssid + "\n\n🔑  " + config.getPassphrase())
            .setNegativeButton(stopLabel, (dialog, which) -> closeWifi())
            .setPositiveButton(android.R.string.ok, null).create();
        wifiDialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        wifiDialog.setOnDismissListener(dialog -> { if (dialog == wifiDialog) wifiDialog = null; });
        wifiDialog.show();
    }

    private void unavailable() {
        if (!isFinishing() && !isDestroyed())
            Toast.makeText(this, "Wi-Fi  ·  " + wifiLabel + "  ✕", Toast.LENGTH_LONG).show();
    }

    private void closeWifi() {
        pending = null;
        if (wifiDialog != null) wifiDialog.dismiss();
        if (hotspot != null) hotspot.close();
        hotspot = null;
    }

    @Override public void onDestroy() {
        closeWifi();
        super.onDestroy();
    }

    @Override
    public void onCreate(final Bundle state) {
        // Qt documents this option for Android threads that survive native main().
        // HWUI owns detached workers, so Android must own the final process exit.
        // Configure the shared Activity before starting Qt, including test APKs.
        try {
            Os.setenv("QT_ANDROID_NO_EXIT_CALL", "1", true);
        } catch (ErrnoException error) {
            throw new IllegalStateException("Cannot configure Qt Android shutdown", error);
        }
        super.onCreate(state);
        if (Build.VERSION.SDK_INT >= 35) {
            final View content = findViewById(android.R.id.content);
            content.setOnApplyWindowInsetsListener((view, insets) -> {
                final var covered = insets.getInsets(WindowInsets.Type.ime()
                    | WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                view.setPadding(covered.left, covered.top, covered.right, covered.bottom);
                return insets.inset(covered.left, covered.top, covered.right, covered.bottom);
            });
        }
    }
}
