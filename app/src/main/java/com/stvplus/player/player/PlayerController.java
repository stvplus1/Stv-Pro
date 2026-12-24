package com.stvplus.player.player;

import android.content.Context;
import android.net.Uri;
import android.util.Base64;
import androidx.annotation.NonNull;
import androidx.annotation.OptIn;
import androidx.media3.common.C;
import androidx.media3.common.Format;
import androidx.media3.common.MediaItem;
import androidx.media3.common.MimeTypes;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player;
import androidx.media3.common.Tracks;
import androidx.media3.common.VideoSize;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.datasource.DefaultHttpDataSource;
import androidx.media3.exoplayer.DefaultLoadControl;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.dash.DashMediaSource;
import androidx.media3.exoplayer.drm.DefaultDrmSessionManager;
import androidx.media3.exoplayer.drm.DrmSessionManager;
import androidx.media3.exoplayer.drm.FrameworkMediaDrm;
import androidx.media3.exoplayer.drm.LocalMediaDrmCallback;
import androidx.media3.exoplayer.hls.HlsMediaSource;
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;
import androidx.media3.exoplayer.source.MediaSource;
import androidx.media3.ui.AspectRatioFrameLayout;
import androidx.media3.ui.PlayerView;
import com.stvplus.player.model.Channel;
import org.json.JSONArray;
import org.json.JSONObject;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

@OptIn(markerClass = UnstableApi.class)
public class PlayerController {
    private static final String DEFAULT_USER_AGENT = "And$MyTV";

    public interface Callback {
        void onBuffering();
        void onReady();
        void onError(String reason);
        void onVideoSize(int width, int height);
        void onCodecInfo(String codecSummary);
    }

    private final Context context;
    private final PlayerView playerView;
    private final Callback callback;
    private ExoPlayer player;
    private int resizeModeIndex = 0; // 0=FIT, 1=FILL, 2=ZOOM

    public PlayerController(Context context, PlayerView playerView, Callback callback) {
        this.context = context.getApplicationContext();
        this.playerView = playerView;
        this.callback = callback;
    }

    private void ensurePlayer() {
        if (player != null) return;

        DefaultLoadControl loadControl = new DefaultLoadControl.Builder()
                .setBufferDurationsMs(
                        15_000, // minBufferMs
                        30_000, // maxBufferMs
                        1_500,  // bufferForPlaybackMs (fast channel switch)
                        3_000   // bufferForPlaybackAfterRebufferMs
                )
                .setPrioritizeTimeOverSizeThresholds(true)
                .build();

        player = new ExoPlayer.Builder(context)
                .setLoadControl(loadControl)
                .build();

        player.addListener(new Player.Listener() {
            @Override
            public void onPlaybackStateChanged(int state) {
                if (state == Player.STATE_BUFFERING) {
                    callback.onBuffering();
                } else if (state == Player.STATE_READY) {
                    callback.onReady();
                }
            }

            @Override
            public void onVideoSizeChanged(@NonNull VideoSize videoSize) {
                if (videoSize.width > 0 && videoSize.height > 0) {
                    callback.onVideoSize(videoSize.width, videoSize.height);
                }
            }

            @Override
            public void onTracksChanged(@NonNull Tracks tracks) {
                String videoCodec = "";
                String audioCodec = "";
                for (Tracks.Group group : tracks.getGroups()) {
                    if (!group.isSelected()) continue;
                    for (int i = 0; i < group.length; i++) {
                        if (!group.isTrackSelected(i)) continue;
                        Format f = group.getTrackFormat(i);
                        if (group.getType() == C.TRACK_TYPE_VIDEO && videoCodec.isEmpty()) {
                            videoCodec = shortCodec(f.sampleMimeType);
                        } else if (group.getType() == C.TRACK_TYPE_AUDIO && audioCodec.isEmpty()) {
                            audioCodec = shortCodec(f.sampleMimeType);
                        }
                    }
                }
                String summary = videoCodec.isEmpty() ? audioCodec
                        : (audioCodec.isEmpty() ? videoCodec : videoCodec + "/" + audioCodec);
                if (!summary.isEmpty()) callback.onCodecInfo(summary);
            }

            @Override
            public void onPlayerError(@NonNull PlaybackException error) {
                callback.onError(error.getErrorCodeName());
            }
        });

        playerView.setPlayer(player);
        applyResizeMode();
    }

    public void play(Channel ch) {
        if (ch == null || ch.url == null || ch.url.trim().isEmpty()) {
            callback.onError("INVALID_URL");
            return;
        }
        ensurePlayer();
        callback.onBuffering();

        Map<String, String> headers = new HashMap<>();
        if (ch.referer != null && !ch.referer.trim().isEmpty()) {
            headers.put("Referer", ch.referer.trim());
        }
        String ua = (ch.userAgent != null && !ch.userAgent.trim().isEmpty())
                ? ch.userAgent.trim() : DEFAULT_USER_AGENT;

        DefaultHttpDataSource.Factory httpFactory = new DefaultHttpDataSource.Factory()
                .setUserAgent(ua)
                .setDefaultRequestProperties(headers)
                .setAllowCrossProtocolRedirects(true)
                .setConnectTimeoutMs(15_000)
                .setReadTimeoutMs(15_000);

        DrmSessionManager drmManager = null;
        if (ch.hasClearKey()) {
            drmManager = buildClearKeyManager(ch.drmKeyId, ch.drmKey);
        }

        String url = ch.url.trim();
        String lowerUrl = url.toLowerCase();
        String type = ch.type == null ? "" : ch.type.trim().toLowerCase();

        boolean isDash = type.equals("dash") || type.equals("shaka")
                || lowerUrl.contains(".mpd") || (ch.hasClearKey() && !lowerUrl.contains(".m3u8"));
        boolean isHls = type.equals("hls") || lowerUrl.contains(".m3u8");

        MediaItem.Builder itemBuilder = new MediaItem.Builder().setUri(Uri.parse(url));
        MediaSource mediaSource;
        final DrmSessionManager finalDrm = drmManager;

        if (isDash) {
            itemBuilder.setMimeType(MimeTypes.APPLICATION_MPD);
            DashMediaSource.Factory factory = new DashMediaSource.Factory(httpFactory);
            if (finalDrm != null) factory.setDrmSessionManagerProvider(item -> finalDrm);
            mediaSource = factory.createMediaSource(itemBuilder.build());
        } else if (isHls) {
            itemBuilder.setMimeType(MimeTypes.APPLICATION_M3U8);
            HlsMediaSource.Factory factory = new HlsMediaSource.Factory(httpFactory);
            if (finalDrm != null) factory.setDrmSessionManagerProvider(item -> finalDrm);
            mediaSource = factory.createMediaSource(itemBuilder.build());
        } else {
            DefaultMediaSourceFactory factory = new DefaultMediaSourceFactory(httpFactory);
            if (finalDrm != null) factory.setDrmSessionManagerProvider(item -> finalDrm);
            mediaSource = factory.createMediaSource(itemBuilder.build());
        }

        player.setMediaSource(mediaSource);
        player.prepare();
        player.setPlayWhenReady(true);
    }

    private DrmSessionManager buildClearKeyManager(String keyId, String key) {
        try {
            JSONObject keyObj = new JSONObject();
            keyObj.put("kty", "oct");
            keyObj.put("kid", toBase64Url(keyId));
            keyObj.put("k", toBase64Url(key));

            JSONArray keysArr = new JSONArray();
            keysArr.put(keyObj);

            JSONObject license = new JSONObject();
            license.put("keys", keysArr);
            license.put("type", "temporary");

            byte[] responseBytes = license.toString().getBytes(StandardCharsets.UTF_8);
            LocalMediaDrmCallback drmCallback = new LocalMediaDrmCallback(responseBytes);

            return new DefaultDrmSessionManager.Builder()
                    .setUuidAndExoMediaDrmProvider(C.CLEARKEY_UUID, FrameworkMediaDrm.DEFAULT_PROVIDER)
                    .setMultiSession(false)
                    .build(drmCallback);
        } catch (Exception e) {
            return null;
        }
    }

    private String toBase64Url(String input) {
        String clean = input.trim().replace("-", "").replace(" ", "");
        if (clean.matches("[0-9a-fA-F]+") && clean.length() % 2 == 0) {
            byte[] bytes = new byte[clean.length() / 2];
            for (int i = 0; i < clean.length(); i += 2) {
                bytes[i / 2] = (byte) Integer.parseInt(clean.substring(i, i + 2), 16);
            }
            return Base64.encodeToString(bytes, Base64.URL_SAFE | Base64.NO_PADDING | Base64.NO_WRAP);
        }
        return input.trim().replace("=", "");
    }

    private String shortCodec(String mime) {
        if (mime == null) return "";
        if (mime.contains("avc")) return "h264";
        if (mime.contains("hevc")) return "hevc";
        if (mime.contains("mp4a")) return "aac";
        if (mime.contains("ac3")) return "ac3";
        if (mime.contains("eac3")) return "eac3";
        return mime.substring(mime.indexOf('/') + 1);
    }

    public String cycleResizeMode() {
        resizeModeIndex = (resizeModeIndex + 1) % 3;
        applyResizeMode();
        return getResizeLabel();
    }

    public String getResizeLabel() {
        return resizeModeIndex == 1 ? "FILL" : (resizeModeIndex == 2 ? "ZOOM" : "FIT");
    }

    private void applyResizeMode() {
        if (resizeModeIndex == 1) {
            playerView.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_FILL);
        } else if (resizeModeIndex == 2) {
            playerView.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_ZOOM);
        } else {
            playerView.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_FIT);
        }
    }

    public void release() {
        playerView.setPlayer(null);
        if (player != null) {
            player.release();
            player = null;
        }
    }
}
