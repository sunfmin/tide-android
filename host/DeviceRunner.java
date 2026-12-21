package dev.tide.test;

import android.app.Activity;
import android.app.KeyguardManager;
import android.os.PowerManager;
import android.app.Instrumentation;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Base64;
import android.view.MotionEvent;
import android.view.PixelCopy;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;

/** Runs only in the target's process, from a separate, same-signed test APK. */
public class DeviceRunner extends Instrumentation {
    private volatile Activity activity;
    private String orientation = "system";
    private JSONObject app;
    private String liveChannel;
    protected JSONObject expectedState;
    private String position = "launch";
    private int frames;
    protected String variant = "system";
    private final Handler main = new Handler(Looper.getMainLooper());

    @Override public void onCreate(Bundle args) {
        super.onCreate(args);
        if (args != null) variant = args.getString("tide_variant", "system");
        if (args != null) liveChannel = args.getString("tide_live");
        if (args != null) orientation = args.getString("tide_orientation", "system");
        start();
    }

    @Override public void callActivityOnCreate(Activity target, Bundle state) {
        if (getTargetContext().getPackageName().equals(target.getPackageName())) {
            activity = target;
            if ("portrait".equals(orientation))
                target.setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);
            if ("landscape".equals(orientation))
                target.setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE);
        }
        super.callActivityOnCreate(target, state);
    }

    // This flag is scoped to visible instrumentation activities. A user can
    // still switch apps or lock the device. Normal app launches are unchanged.
    @Override public void callActivityOnResume(Activity target) {
        super.callActivityOnResume(target);
        if (getTargetContext().getPackageName().equals(target.getPackageName()))
            target.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
    }

    private static String read(InputStream input) throws Exception {
        try (InputStream in = input) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buf = new byte[4096];
            int n;
            while ((n = in.read(buf)) != -1) out.write(buf, 0, n);
            return out.toString("UTF-8");
        }
    }

    protected final <T> T ui(Callable<T> fn) throws Exception {
        FutureTask<T> task = new FutureTask<>(fn);
        main.post(task);
        return task.get(5, TimeUnit.SECONDS);
    }

    private static void require(boolean valid, String detail) {
        if (!valid) throw new IllegalStateException(detail);
    }

    protected final ViewGroup root() {
        return (ViewGroup)activity.findViewById(android.R.id.content);
    }

    private static void collect(View v, List<String> texts, List<Button> buttons) {
        if (!v.isShown() || v.getAlpha() == 0f) return;
        if (v instanceof Button) buttons.add((Button)v);
        else if (v instanceof TextView) texts.add(((TextView)v).getText().toString());
        if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup)v;
            for (int i = 0; i < g.getChildCount(); i++) collect(g.getChildAt(i), texts, buttons);
        }
    }

    private void check(String id) throws Exception {
        JSONObject scene = app.getJSONObject("scenes").getJSONObject(id);
        require(activity.hasWindowFocus(), "app window lost focus");
        if (!"system".equals(orientation)) {
            int w = root().getWidth(), h = root().getHeight();
            require("portrait".equals(orientation) ? h > w : w > h,
                    "expected " + orientation + " window, got " + w + " x " + h);
        }
        checkScene(id, scene);
    }

    protected void checkScene(String id, JSONObject scene) throws Exception {
        View child = root().getChildAt(0);
        Object tag = child == null ? null : child.getTag();
        if (tag != null) {
            require(("tide.scene:" + id).equals(tag), "expected " + id + ", got " + tag);
        } else {
            // Legacy projects did not tag the root. Refuse an ambiguous title.
            JSONObject all = app.getJSONObject("scenes");
            java.util.Iterator<String> ids = all.keys();
            while (ids.hasNext()) {
                String other = ids.next();
                require(id.equals(other) || !scene.getString("title").equals(all.getJSONObject(other).getString("title")),
                        "Ambiguous legacy scene. Tag the root with tide.scene:" + id);
            }
        }
        List<String> texts = new ArrayList<>();
        List<Button> buttons = new ArrayList<>();
        collect(root(), texts, buttons);
        for (String key : new String[]{"title","kicker","body"}) {
            String expected = scene.getString(key);
            require(texts.contains(expected), "wrong " + key + " for " + id);
        }
        JSONArray actions = scene.getJSONArray("actions");
        require(buttons.size() == actions.length(), "unexpected button count for " + id);
        for (int i = 0; i < buttons.size(); i++) {
            Button b = buttons.get(i);
            JSONObject a = actions.getJSONObject(i);
            require(a.getString("id").equals(b.getTag()) && a.getString("label").contentEquals(b.getText())
                    && b.isClickable() && b.isEnabled(), "wrong or disabled button " + a.getString("id"));
        }
    }

    private void await(final String scene) throws Exception {
        long end = SystemClock.uptimeMillis() + 4500;
        while (true) {
            String problem = ui(new Callable<String>() {
                public String call() throws Exception {
                    try { check(scene); return null; }
                    catch (IllegalStateException e) { return e.getMessage(); }
                }
            });
            if (problem == null) return;
            if (problem.startsWith("Ambiguous legacy")) throw new IllegalStateException(problem);
            if (SystemClock.uptimeMillis() >= end) {
                try { capture(); } catch (Exception ignored) { // Keep the original assertion if the window disappeared.
                }
                throw new IllegalStateException(problem);
            }
            SystemClock.sleep(75);
        }
    }

    protected void reveal(String id) {
        View v = root().findViewWithTag(id);
        require(v instanceof Button && v.isEnabled(), "missing button " + id);
        v.requestRectangleOnScreen(new Rect(0, 0, v.getWidth(), v.getHeight()), true);
    }

    protected void waitForReveal(String id) throws Exception {
        waitForIdleSync();
    }

    protected void input(String field, String text) throws Exception {
        throw new IllegalStateException("Unsupported input field " + field);
    }

    protected float[] center(String id) {
        View v = root().findViewWithTag(id);
        Rect visible = new Rect();
        require(v != null && v.getLocalVisibleRect(visible), "button offscreen: " + id);
        int[] origin = new int[2];
        v.getLocationInWindow(origin);
        return new float[]{origin[0] + visible.centerX(), origin[1] + visible.centerY()};
    }

    protected final void tap(final String id) throws Exception {
        ui(new Callable<Void>() {
            public Void call() {
                reveal(id);
                return null;
            }
        });
        waitForReveal(id);
        // Dispatch within this activity only. No display-wide coordinates or shell input.
        ui(new Callable<Void>() {
            public Void call() {
                require(activity.hasWindowFocus(), "app lost focus: " + id);
                float[] point = center(id);
                long t = SystemClock.uptimeMillis();
                for (int action : new int[]{MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP}) {
                    MotionEvent event = MotionEvent.obtain(t, SystemClock.uptimeMillis(), action,
                            point[0], point[1], 0);
                    try { require(activity.dispatchTouchEvent(event), "unhandled touch: " + id); }
                    finally { event.recycle(); }
                }
                return null;
            }
        });
        waitForIdleSync();
    }

    private void emit(String key, String value) {
        Bundle b = new Bundle();
        b.putString(key, value);
        sendStatus(1, b);
    }

    private Bitmap copyContent() throws Exception {
        final java.util.concurrent.ArrayBlockingQueue<Integer> result =
                new java.util.concurrent.ArrayBlockingQueue<>(1);
        Bitmap bmp = ui(new Callable<Bitmap>() {
            public Bitmap call() {
                View content = root();
                require(activity.hasWindowFocus(), "cannot capture an unfocused window");
                int[] xy = new int[2];
                content.getLocationInWindow(xy);
                int w = content.getWidth(), h = content.getHeight();
                Bitmap image = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
                PixelCopy.request(activity.getWindow(),new Rect(xy[0],xy[1],xy[0]+w,xy[1]+h),
                    image, new PixelCopy.OnPixelCopyFinishedListener() {
                        public void onPixelCopyFinished(int code) { result.offer(code); }
                    }, main);
                return image;
            }
        });
        Integer code = result.poll(5, TimeUnit.SECONDS);
        require(code != null && code == PixelCopy.SUCCESS, "PixelCopy error " + code);
        return bmp;
    }

    private void capture() throws Exception { capture(false); }

    protected final Bitmap settledContent(boolean inPlace) throws Exception {
        waitForIdleSync();
        SystemClock.sleep(inPlace ? 420 : 240);
        Bitmap bmp = copyContent();
        // In-place actions retain the original control while its ripple fades.
        // Require successive identical renders. Do not mask or tolerate any pixels.
        if (inPlace) {
            long end = SystemClock.uptimeMillis() + 3000;
            int stable = 0;
            while (stable < 2) {
                require(SystemClock.uptimeMillis() < end, "window still changing after action");
                SystemClock.sleep(120);
                Bitmap next = copyContent();
                stable = bmp.sameAs(next) ? stable + 1 : 0;
                bmp.recycle();
                bmp = next;
            }
        }
        return bmp;
    }

    private void capture(boolean inPlace) throws Exception {
        Bitmap bmp = settledContent(inPlace);
        ByteArrayOutputStream png = new ByteArrayOutputStream();
        require(bmp.compress(Bitmap.CompressFormat.PNG, 100, png), "PNG encoding failed");
        bmp.recycle();
        String data = Base64.encodeToString(png.toByteArray(), Base64.NO_WRAP);
        for (int i=0; i<data.length(); i+=16384)
            emit("tide_png", data.substring(i, Math.min(data.length(), i+16384)));
        emit("tide_frame", Integer.toString(++frames));
    }

    protected boolean includeCase(String name) { return true; }
    protected void prepareCase(Intent launch) {}
    protected void finishCase() throws Exception {}
    protected void live(String channel, JSONObject app, JSONArray scenarios) throws Exception {
        throw new IllegalStateException("Live requires Compose");
    }

    protected final void openFixture(String fixture, String display) {
        boolean todo = "todo".equals(app.optString("kind"));
        String activityName = todo ? "dev.tide.todo.MainActivity" : "dev.tide.walk.MainActivity";
        Intent launch = new Intent(Intent.ACTION_MAIN)
                .setClassName(getTargetContext().getPackageName(), activityName)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
        if (todo) {
            require("empty".equals(fixture) || "sample".equals(fixture) || "loadError".equals(fixture),
                    "Choose a test fixture");
            launch.putExtra("dev.tide.test.FIXTURE", fixture);
        }
        launch.putExtra("dev.tide.test.VARIANT", display);
        launch.putExtra("dev.tide.test.DRIVEN", true);
        startActivitySync(launch);
        waitForIdleSync();
    }

    private void runCase(JSONObject scenario) throws Exception {
        String name = scenario.getString("name");
        boolean todo = "todo".equals(app.optString("kind"));
        String current = todo ? scenario.getString("start") : app.getString("start");
        expectedState = todo ? scenario.getJSONObject("state") : null;
        position = name + " start " + current;
        String pkg = getTargetContext().getPackageName();
        String activityName = todo ? "dev.tide.todo.MainActivity" : "dev.tide.walk.MainActivity";
        Intent launch = new Intent(Intent.ACTION_MAIN).setClassName(pkg, activityName)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
        if (todo) launch.putExtra("dev.tide.test.FIXTURE", scenario.getString("fixture"));
        if (!"system".equals(variant)) launch.putExtra("dev.tide.test.VARIANT", variant);
        prepareCase(launch);
        startActivitySync(launch);
        await(current);
        capture();
        JSONArray steps = scenario.getJSONArray("steps");
        for (int i = 0; i < steps.length(); i++) {
            JSONObject step = steps.getJSONObject(i);
            String action = step.getString("tap");
            position = name + " step " + (i+1) + ": " + current + "." + action + " -> " + step.getString("expect");
            if (todo && "input:title".equals(action)) {
                require(step.get("text") instanceof String, "input text must be a string");
                input("title", step.getString("text"));
            }
            else tap(action);
            expectedState = todo ? step.getJSONObject("state") : null;
            boolean inPlace = current.equals(step.getString("expect"));
            current = step.getString("expect");
            await(current);
            capture(inPlace);
        }
        finishCase();
    }

    @Override public void onStart() {
        Bundle output = new Bundle();
        try {
            require(getTargetContext().getSystemService(PowerManager.class).isInteractive()
                    && !getTargetContext().getSystemService(KeyguardManager.class).isDeviceLocked(),
                    "Unlock the device before running the test");
            app = new JSONObject(read(getTargetContext().getAssets().open("app.json")));
            JSONArray scenarios = new JSONArray(read(getContext().getAssets().open("scenarios.json")));
            if (liveChannel != null) {
                live(liveChannel, app, scenarios);
                finish(Activity.RESULT_OK, output);
                return;
            }
            for (int i=0; i<scenarios.length(); i++) {
                JSONObject scenario = scenarios.getJSONObject(i);
                if (includeCase(scenario.getString("name"))) runCase(scenario);
            }
            require(frames > 0, "No matching scenarios");
            output.putInt("tide_pass", frames);
            finish(Activity.RESULT_OK, output);
        } catch (Throwable failure) {
            String message = (position + ": " + failure).replace('\n', ' ').replace('\r', ' ');
            output.putString("tide_error", message.substring(0, Math.min(800, message.length())));
            finish(Activity.RESULT_CANCELED, output);
        }
    }
}
