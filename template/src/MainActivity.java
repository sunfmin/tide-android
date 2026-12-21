package dev.tide.walk;

import android.app.Activity;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;

public final class MainActivity extends Activity {
    private static final int INK = 0xff153d37, GREEN = 0xff134f46;
    private JSONObject app;
    private String current;

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        try (InputStream in = getAssets().open("app.json")) {
            ByteArrayOutputStream bytes = new ByteArrayOutputStream();
            byte[] buffer = new byte[4096];
            int n;
            while ((n = in.read(buffer)) != -1) bytes.write(buffer, 0, n);
            app = new JSONObject(bytes.toString("UTF-8"));
            String start = app.getString("start");
            show(saved == null ? start : saved.getString("scene", start));
        } catch (IOException | JSONException e) {
            throw new IllegalStateException("Invalid assets/app.json", e);
        }
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        state.putString("scene", current);
        super.onSaveInstanceState(state);
    }

    @Override public void onBackPressed() {
        if (current.equals(app.optString("start"))) super.onBackPressed();
        else show(app.optString("start"));
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private void add(LinearLayout parent, View child, int gap) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
        p.topMargin = dp(gap);
        parent.addView(child, p);
    }

    private TextView text(String value, int sp, int color, boolean bold) {
        TextView view = new TextView(this);
        view.setText(value);
        view.setTextColor(color);
        view.setTextSize(sp);
        view.setLineSpacing(dp(3), 1);
        if (bold) view.setTypeface(Typeface.DEFAULT_BOLD);
        return view;
    }

    private void show(String id) {
        current = id;
        JSONObject scene = app.optJSONObject("scenes").optJSONObject(id);
        ScrollView page = new ScrollView(this);
        page.setTag("tide.scene:" + id);
        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        int margin = Math.max(dp(22), (getResources().getDisplayMetrics().widthPixels - dp(520)) / 2);
        column.setPadding(margin, dp(20), margin, dp(28));
        page.addView(column);
        add(column, text(app.optString("name"), 19, INK, true), 0);
        ImageView image = new ImageView(this);
        image.setImageResource(R.drawable.bay);
        image.setAdjustViewBounds(true);
        image.setScaleType(ImageView.ScaleType.FIT_CENTER);
        add(column, image, 18);
        add(column, text(scene.optString("kicker"), 14, GREEN, true), 24);
        TextView title = text(scene.optString("title"), 30, INK, true);
        if (android.os.Build.VERSION.SDK_INT >= 28) title.setAccessibilityHeading(true);
        add(column, title, 6);
        TextView body = text(scene.optString("body"), 17, 0xff48615b, false);
        body.setLineSpacing(dp(6), 1);
        add(column, body, 12);
        JSONArray actions = scene.optJSONArray("actions");
        for (int i = 0; i < actions.length(); i++) {
            final JSONObject action = actions.optJSONObject(i);
            Button button = new Button(this);
            button.setText(action.optString("label"));
            button.setTag(action.optString("id"));
            button.setTextSize(17);
            button.setAllCaps(false);
            button.setGravity(Gravity.CENTER);
            button.setTextColor(i == 0 ? Color.WHITE : GREEN);
            button.setMinHeight(dp(56));
            button.setPadding(dp(16), dp(13), dp(16), dp(13));
            GradientDrawable shape = new GradientDrawable();
            shape.setCornerRadius(dp(18));
            shape.setColor(i == 0 ? GREEN : 0xffe2ede4);
            button.setBackground(new RippleDrawable(ColorStateList.valueOf(0x338baba1), shape, null));
            button.setStateListAnimator(null);
            button.setOnClickListener(new View.OnClickListener() {
                @Override public void onClick(View v) { show(action.optString("to")); }
            });
            add(column, button, i == 0 ? 28 : 12);
        }
        setContentView(page);
        setTitle(scene.optString("title"));
    }
}
