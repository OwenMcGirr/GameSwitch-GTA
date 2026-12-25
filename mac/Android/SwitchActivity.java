package app.gameswitch.f1;

import android.app.Activity;
import android.net.LocalSocket;
import android.net.LocalSocketAddress;
import android.os.*;
import android.view.*;
import android.widget.TextView;
import java.io.IOException;
import java.util.concurrent.*;

public final class SwitchActivity extends Activity {
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private TextView pad;
    private boolean active, key, touch, connected;
    private int pointer = -1;
    private LocalSocket socket; // Only accessed by io.
    private long retry;
    private final Runnable pulse = new Runnable() {
        public void run() {
            if (active) { send(); main.postDelayed(this, 55); }
        }
    };
    public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        pad = new TextView(this);
        pad.setGravity(Gravity.CENTER);
        pad.setTextSize(34);
        pad.setTextColor(0xffffffff);
        pad.setClickable(true);
        pad.setOnTouchListener((v,e) -> {
            int action = e.getActionMasked();
            if (action == MotionEvent.ACTION_CANCEL) { cancel(); return true; }
            if (!active) return true;
            if (action == MotionEvent.ACTION_DOWN) {
                pointer = e.getPointerId(0);
                touch = true;
            } else if ((action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_POINTER_UP)
                    && pointer == e.getPointerId(e.getActionIndex())) {
                pointer = -1;
                touch = false;
            } else return true;
            send(); draw();
            return true;
        });
        setContentView(pad);
        draw();
    }
    private void draw() {
        boolean down = touch || key;
        pad.setBackgroundColor(!connected ? 0xff29374a : down ? 0xff106851 : 0xff073c54);
        pad.setText(!connected ? "Connecting to Mac…" : down ? "F1\nRelease" : "F1\nTouch and hold");
    }
    public boolean dispatchKeyEvent(KeyEvent e) {
        if (e.getKeyCode() != KeyEvent.KEYCODE_F1) return super.dispatchKeyEvent(e);
        if (!active) return true;
        if (e.isCanceled()) { cancel(); return true; }
        if (e.getAction() == KeyEvent.ACTION_DOWN && e.getRepeatCount() == 0) key = true;
        else if (e.getAction() == KeyEvent.ACTION_UP) key = false;
        else return true;
        send(); draw();
        return true;
    }
    private void send() {
        final boolean down = key || touch;
        final long stamp = SystemClock.elapsedRealtime();
        io.execute(() -> {
            long t = SystemClock.elapsedRealtime();
            if (t - stamp > 150) { close(); return; }
            try {
                if (socket == null) {
                    if (down || t < retry) return;
                    socket = new LocalSocket();
                    socket.connect(new LocalSocketAddress("gameswitch.f1.v1", LocalSocketAddress.Namespace.ABSTRACT));
                    socket.setSoTimeout(200);
                }
                socket.getOutputStream().write(down ? '1' : '0');
                if (socket.getInputStream().read() != '+') throw new IOException();
                main.post(() -> { if (active && !connected) { connected = true; draw(); } });
            } catch (IOException ex) { close(); }
        });
    }
    private void close() {
        if (socket != null) {
            try { socket.close(); } catch (IOException ignored) {}
            socket = null;
        }
        retry = SystemClock.elapsedRealtime() + 400;
        main.post(() -> { connected = false; draw(); });
    }
    private void cancel() {
        key = touch = false;
        pointer = -1;
        connected = false;
        draw();
        io.execute(this::close);
    }
    public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus);
        active = focus;
        main.removeCallbacks(pulse);
        if (focus) {
            getWindow().getDecorView().setSystemUiVisibility(5894);
            pulse.run();
        } else cancel();
    }
    protected void onPause() {
        active = false;
        main.removeCallbacks(pulse);
        cancel();
        super.onPause();
    }
    protected void onDestroy() { io.shutdown(); super.onDestroy(); }
}
