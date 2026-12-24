package com.stvplus.player.data;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import androidx.annotation.NonNull;
import com.stvplus.player.model.Channel;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.io.FileWriter;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Iterator;
import java.util.List;
import java.util.concurrent.TimeUnit;
import okhttp3.Call;
import okhttp3.Callback;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.Response;

public class ChannelRepository {
    public static final String FIREBASE_URL =
            "https://device-streaming-7f131ba4-default-rtdb.europe-west1.firebasedatabase.app/.json";
    public static final String JSON_URL =
            "https://gist.githubusercontent.com/stvplus1/e74952cff0c8c6ce1699923db339eb0f/raw/77fd57e01b13bf99cd16432326086469b8e5f676/channels.json";

    public interface LoadCallback {
        void onSuccess(List<Channel> channels, boolean fromCache);
        void onError(String message);
    }

    private final Context context;
    private final OkHttpClient client;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private Call activeCall;

    public ChannelRepository(Context context) {
        this.context = context.getApplicationContext();
        this.client = new OkHttpClient.Builder()
                .connectTimeout(15, TimeUnit.SECONDS)
                .readTimeout(15, TimeUnit.SECONDS)
                .build();
    }

    public void fetchChannels(String source, LoadCallback callback) {
        if (activeCall != null) {
            activeCall.cancel();
        }
        String url = "firebase".equals(source) ? FIREBASE_URL : JSON_URL;
        Request request = new Request.Builder().url(url).build();

        activeCall = client.newCall(request);
        activeCall.enqueue(new Callback() {
            @Override
            public void onFailure(@NonNull Call call, @NonNull IOException e) {
                if (call.isCanceled()) return;
                fallbackToCache(source, callback);
            }

            @Override
            public void onResponse(@NonNull Call call, @NonNull Response response) {
                try (Response res = response) {
                    if (!res.isSuccessful() || res.body() == null) {
                        fallbackToCache(source, callback);
                        return;
                    }
                    String body = res.body().string();
                    List<Channel> parsed = parseChannels(body, source);
                    if (parsed.isEmpty()) {
                        fallbackToCache(source, callback);
                        return;
                    }
                    writeCache(source, body);
                    mainHandler.post(() -> callback.onSuccess(parsed, false));
                } catch (Exception e) {
                    fallbackToCache(source, callback);
                }
            }
        });
    }

    private void fallbackToCache(String source, LoadCallback callback) {
        String cached = readCache(source);
        if (cached != null) {
            try {
                List<Channel> parsed = parseChannels(cached, source);
                if (!parsed.isEmpty()) {
                    mainHandler.post(() -> callback.onSuccess(parsed, true));
                    return;
                }
            } catch (Exception ignored) { }
        }
        mainHandler.post(() -> callback.onError("ئینتەرنێت یا خاڤە یان داتا خەلەتن"));
    }

    private List<Channel> parseChannels(String raw, String source) throws Exception {
        String trimmed = raw.trim();
        JSONArray array = new JSONArray();

        if (trimmed.startsWith("[")) {
            array = new JSONArray(trimmed);
        } else if (trimmed.startsWith("{")) {
            JSONObject root = new JSONObject(trimmed);
            boolean foundArray = false;
            Iterator<String> keys = root.keys();
            while (keys.hasNext()) {
                Object val = root.opt(keys.next());
                if (val instanceof JSONArray) {
                    JSONArray sub = (JSONArray) val;
                    for (int i = 0; i < sub.length(); i++) array.put(sub.opt(i));
                    foundArray = true;
                }
            }
            if (!foundArray) {
                keys = root.keys();
                while (keys.hasNext()) {
                    Object val = root.opt(keys.next());
                    if (val instanceof JSONObject) array.put(val);
                }
            }
        }

        List<Channel> result = new ArrayList<>();
        for (int i = 0; i < array.length(); i++) {
            JSONObject obj = array.optJSONObject(i);
            if (obj == null) continue;

            String streamUrl = firstNonEmpty(obj, "url", "Url", "link", "Link", "stream_url", "stream");
            if (streamUrl.isEmpty()) continue;

            Channel ch = new Channel();
            ch.id = obj.optInt("id", obj.optInt("Id", i + 1));
            ch.name = firstNonEmpty(obj, "name", "Name", "title", "Title", "tvg_name");
            if (ch.name.isEmpty()) ch.name = "کەناڵ " + (i + 1);
            ch.url = streamUrl;
            ch.logo = firstNonEmpty(obj, "logo", "Logo", "icon", "Icon");
            String rawGroup = firstNonEmpty(obj, "group", "Group", "category", "Category");
            if (rawGroup.isEmpty()) rawGroup = "فیلم";
            ch.group = "firebase".equals(source) ? normalizeGroup(rawGroup) : rawGroup;

            ch.type = firstNonEmpty(obj, "type", "Type");
            ch.referer = firstNonEmpty(obj, "referer", "Referer");
            ch.userAgent = firstNonEmpty(obj, "userAgent", "user_agent", "User-Agent");
            ch.drmKeyId = firstNonEmpty(obj, "drmKeyId", "drm_key_id", "keyId");
            ch.drmKey = firstNonEmpty(obj, "drmKey", "drm_key", "key");
            ch.watermark = firstNonEmpty(obj, "watermark");
            ch.ticker = firstNonEmpty(obj, "ticker");
            ch.epg = firstNonEmpty(obj, "epg");
            ch.epgImage = firstNonEmpty(obj, "epg_image");
            ch.bannerText = firstNonEmpty(obj, "banner_text");
            ch.bannerImg = firstNonEmpty(obj, "banner_img");
            ch.radioBg = firstNonEmpty(obj, "radio_bg");

            result.add(ch);
        }

        Collections.sort(result, (a, b) -> Integer.compare(a.id, b.id));
        return result;
    }

    private String normalizeGroup(String raw) {
        String u = raw.toUpperCase();
        if (u.contains("KURD") || raw.equals("کوردستان") || raw.equals("کوردی")) return "KURDISH";
        if (u.contains("SPORT") || raw.equals("وەرزش") || raw.equals("وەرزشی")) return "SPORTS";
        if (u.contains("ARAB") || raw.equals("عەرەبی") || raw.equals("عەرەب")) return "ARABIC";
        if (u.contains("TURK") || raw.equals("تورکی") || raw.equals("تورکیا")) return "TURKISH";
        if (u.contains("PERS") || raw.equals("فارسی") || raw.equals("ئێران")) return "PERSIAN";
        if (u.contains("KID") || raw.equals("منداڵان") || raw.equals("زارۆک")) return "KIDS";
        if (u.contains("OSN")) return "OSN";
        if (u.contains("GLOBAL") || raw.equals("جیهانی") || raw.equals("بیانی")) return "GLOBAL";
        if (u.contains("MOVIE") || raw.equals("فیلم") || raw.equals("سینەما")) return "MOVIES";
        if (u.contains("ISLAM") || raw.equals("ئاینی") || raw.equals("ئایینی")) return "ISLAMIC";
        if (raw.equals("ناڤخۆیی") || raw.equals("ناوخۆیی")) return "LOCAL";
        if (u.contains("DOC") || raw.equals("بەڵگەنامەیی") || raw.equals("دیکۆمێنتاری")) return "DOCUMENTARY";
        return raw;
    }

    private String firstNonEmpty(JSONObject obj, String... keys) {
        for (String k : keys) {
            if (!obj.isNull(k)) {
                String v = obj.optString(k, "").trim();
                if (!v.isEmpty()) return v;
            }
        }
        return "";
    }

    private File getCacheFile(String source) {
        return new File(context.getCacheDir(), "channels_cache_" + source + ".json");
    }

    private void writeCache(String source, String data) {
        try (FileWriter fw = new FileWriter(getCacheFile(source))) {
            fw.write(data);
        } catch (IOException ignored) { }
    }

    private String readCache(String source) {
        File file = getCacheFile(source);
        if (!file.exists()) return null;
        StringBuilder sb = new StringBuilder();
        try (BufferedReader br = new BufferedReader(new FileReader(file))) {
            String line;
            while ((line = br.readLine()) != null) sb.append(line);
            return sb.toString();
        } catch (IOException e) {
            return null;
        }
    }

    public void cancel() {
        if (activeCall != null) activeCall.cancel();
    }
}
