package app.squadspeak;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.PointF;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.os.Build;
import android.view.Display;
import android.view.Surface;
import android.view.WindowManager;

/** Latest gravity in screen coordinates, sampled only while an arcade scene is visible. */
public final class ArcadeGravity implements SensorEventListener {
    private final SensorManager sensors;
    private final Display display;
    private PointF latest;

    @SuppressWarnings("deprecation")
    public ArcadeGravity(final Context context) {
        sensors = context.getSystemService(SensorManager.class);
        display = context.getSystemService(WindowManager.class).getDefaultDisplay();
    }

    public boolean start() {
        if (sensors == null || display == null ||
                (Build.VERSION.SDK_INT >= 26 && !ValueAnimator.areAnimatorsEnabled())) return false;
        final Sensor gravity = sensors.getDefaultSensor(Sensor.TYPE_GRAVITY);
        final Sensor source = gravity != null ? gravity : sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
        return source != null && sensors.registerListener(this, source, SensorManager.SENSOR_DELAY_UI);
    }

    public void stop() {
        if (sensors != null) sensors.unregisterListener(this);
    }

    public synchronized PointF gravity() { return latest; }

    @Override public synchronized void onSensorChanged(final SensorEvent event) {
        final float x = -event.values[0] / SensorManager.GRAVITY_EARTH;
        final float y = event.values[1] / SensorManager.GRAVITY_EARTH;
        switch (display.getRotation()) {
            case Surface.ROTATION_90: latest = new PointF(y, -x); break;
            case Surface.ROTATION_180: latest = new PointF(-x, -y); break;
            case Surface.ROTATION_270: latest = new PointF(-y, x); break;
            default: latest = new PointF(x, y); break;
        }
    }

    @Override public void onAccuracyChanged(final Sensor sensor, final int accuracy) {}
}
