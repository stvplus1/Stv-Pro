      - name: Create VOD (Movies & Series) Java files
        run: |
          mkdir -p app/src/main/java/com/stvplus/player/model
          mkdir -p app/src/main/java/com/stvplus/player/data
          mkdir -p app/src/main/java/com/stvplus/player/ui

          cat << 'EOF' > app/src/main/java/com/stvplus/player/model/VodItem.java
          package com.stvplus.player.model;

          import java.util.ArrayList;
          import java.util.List;
          import java.util.Locale;

          public class VodItem {
              public static class SubtitleItem {
                  public final String language;
                  public final String url;

                  public SubtitleItem(String language, String url) {
                      this.language = language == null ? "" : language.trim();
                      this.url = url == null ? "" : url.trim();
                  }
              }

              public final boolean isSeries;
              public final String id;
              public final String uniqueKey;
              public final String title;
              public final String poster;
              public final List<String> groups;
              public final String year;
              public final String rating;
              public final String userAgent;

              // Movie fields
              public final String url;
              public final List<SubtitleItem> subtitles;

              // Series fields
              public final int seasons;
              public final int episodesCount;
              public final String urlPrefix;
              public final String urlSuffix;

              public VodItem(boolean isSeries,
                             String id,
                             String title,
                             String poster,
                             List<String> groups,
                             String year,
                             String rating,
                             String userAgent,
                             String url,
                             List<SubtitleItem> subtitles,
                             int seasons,
                             int episodesCount,
                             String urlPrefix,
                             String urlSuffix) {
                  this.isSeries = isSeries;
                  this.id = id == null ? "" : id.trim();
                  this.title = title == null ? "" : title.trim();
                  this.poster = poster == null ? "" : poster.trim();
                  this.groups = groups == null ? new ArrayList<>() : groups;
                  this.year = year == null ? "" : year.trim();
                  this.rating = rating == null ? "" : rating.trim();
                  this.userAgent = (userAgent == null || userAgent.trim().isEmpty()) ? "And$MyTV" : userAgent.trim();
                  this.url = url == null ? "" : url.trim();
                  this.subtitles = subtitles == null ? new ArrayList<>() : subtitles;
                  this.seasons = Math.max(1, seasons);
                  this.episodesCount = Math.max(1, episodesCount);
                  this.urlPrefix = urlPrefix == null ? "" : urlPrefix.trim();
                  this.urlSuffix = urlSuffix == null ? "" : urlSuffix.trim();

                  // Avoid collisions when series JSON reuses the same "id" (e.g. "1")
                  this.uniqueKey = (isSeries ? "S_" : "M_") + this.id + "_" + Math.abs(this.title.hashCode());
              }

              public boolean hasSubtitles() {
                  return !subtitles.isEmpty();
              }

              public String buildEpisodeUrl(int season, int episode) {
                  String prefix = urlPrefix;
                  String epStr = String.format(Locale.ROOT, "%02d", Math.max(1, episode));
                  String sStr = String.format(Locale.ROOT, "%02d", Math.max(1, season));
                  if (prefix.matches("(?i).*S\\d{1,2}E$")) {
                      prefix = prefix.replaceAll("(?i)S\\d{1,2}E$", "S" + sStr + "E");
                  }
                  return prefix + epStr + urlSuffix;
              }

              public String getGroupsLabel() {
                  if (groups.isEmpty()) return "";
                  StringBuilder sb = new StringBuilder();
                  for (int i = 0; i < groups.size(); i++) {
                      if (i > 0) sb.append(", ");
                      sb.append(groups.get(i));
                  }
                  return sb.toString();
              }

              public ArrayList<String> getSubtitleLabels() {
                  ArrayList<String> list = new ArrayList<>();
                  for (SubtitleItem s : subtitles) {
                      list.add(s.language.isEmpty() ? "Subtitle" : s.language);
                  }
                  return list;
              }

              public ArrayList<String> getSubtitleUrls() {
                  ArrayList<String> list = new ArrayList<>();
                  for (SubtitleItem s : subtitles) {
                      list.add(s.url);
                  }
                  return list;
              }
          }
          EOF

          cat << 'EOF' > app/src/main/java/com/stvplus/player/data/VodRepository.java
          package com.stvplus.player.data;

          import android.content.Context;
          import android.os.Handler;
          import android.os.Looper;
          import com.stvplus.player.model.VodItem;
          import org.json.JSONArray;
          import org.json.JSONObject;
          import java.io.BufferedReader;
          import java.io.File;
          import java.io.FileInputStream;
          import java.io.FileOutputStream;
          import java.io.InputStreamReader;
          import java.net.HttpURLConnection;
          import java.net.URL;
          import java.nio.charset.StandardCharsets;
          import java.util.ArrayList;
          import java.util.List;
          import java.util.Locale;
          import java.util.concurrent.ExecutorService;
          import java.util.concurrent.Executors;

          public class VodRepository {
              public static final String MOVIES_URL =
                      "https://raw.githubusercontent.com/stvplus1/Movies/refs/heads/main/movies1.json";

              // TODO: لینکێ راستی یێ JSON یا زنجیران ل ڤێرە دانە (نوکە هەمان لینکێ movies1.json یێ هاتیە دانان)
              public static final String SERIES_URL =
                      "https://raw.githubusercontent.com/stvplus1/Movies/refs/heads/main/movies1.json";

              public interface Callback {
                  void onSuccess(List<VodItem> items, boolean fromCache);
                  void onError(String message);
              }

              private final Context context;
              private final ExecutorService executor = Executors.newSingleThreadExecutor();
              private final Handler mainHandler = new Handler(Looper.getMainLooper());
              private volatile boolean cancelled = false;

              public VodRepository(Context context) {
                  this.context = context.getApplicationContext();
              }

              public void fetch(boolean isSeries, boolean forceRefresh, Callback callback) {
                  cancelled = false;
                  final String targetUrl = isSeries ? SERIES_URL : MOVIES_URL;
                  final String cacheName = isSeries ? "stv_series_cache.json" : "stv_movies_cache.json";

                  executor.execute(() -> {
                      String raw = null;
                      boolean fromCache = false;

                      if (!forceRefresh) {
                          String cached = readCache(cacheName);
                          if (cached != null && !cached.trim().isEmpty()) {
                              raw = cached;
                              fromCache = true;
                          }
                      }

                      if (raw == null) {
                          try {
                              raw = downloadText(targetUrl);
                              if (raw != null && !raw.trim().isEmpty()) {
                                  writeCache(cacheName, raw);
                              }
                          } catch (Exception e) {
                              String cached = readCache(cacheName);
                              if (cached != null && !cached.trim().isEmpty()) {
                                  raw = cached;
                                  fromCache = true;
                              } else {
                                  postError(callback, "کێشە د هێنانا داتایان دا: " + e.getMessage());
                                  return;
                              }
                          }
                      }

                      if (raw == null || raw.trim().isEmpty()) {
                          postError(callback, "فایلا JSON یا ڤالایە");
                          return;
                      }

                      try {
                          List<VodItem> parsed = isSeries ? parseSeries(raw) : parseMovies(raw);
                          if (isSeries && parsed.isEmpty() && targetUrl.equals(MOVIES_URL)) {
                              postError(callback,
                                      "لینکێ SERIES_URL هێشتا هەمان لینکێ فیلمێنە (movies1.json). تکایە لینکێ زنجیران د VodRepository.java دا بگوهۆڕە.");
                              return;
                          }
                          final boolean finalFromCache = fromCache;
                          postSuccess(callback, parsed, finalFromCache);
                      } catch (Exception e) {
                          postError(callback, "شاشی د خواندنا JSON دا: " + e.getMessage());
                      }
                  });
              }

              public void cancel() {
                  cancelled = true;
              }

              public void shutdown() {
                  cancelled = true;
                  executor.shutdownNow();
              }

              private void postSuccess(Callback cb, List<VodItem> items, boolean fromCache) {
                  if (cancelled || cb == null) return;
                  mainHandler.post(() -> {
                      if (!cancelled) cb.onSuccess(items, fromCache);
                  });
              }

              private void postError(Callback cb, String msg) {
                  if (cancelled || cb == null) return;
                  mainHandler.post(() -> {
                      if (!cancelled) cb.onError(msg);
                  });
              }

              private JSONArray extractArray(String raw) throws Exception {
                  String trimmed = raw.trim();
                  if (trimmed.startsWith("[")) {
                      return new JSONArray(trimmed);
                  }
                  JSONObject root = new JSONObject(trimmed);
                  if (root.has("items") && root.optJSONArray("items") != null) {
                      return root.getJSONArray("items");
                  }
                  if (root.has("movies") && root.optJSONArray("movies") != null) {
                      return root.getJSONArray("movies");
                  }
                  if (root.has("series") && root.optJSONArray("series") != null) {
                      return root.getJSONArray("series");
                  }
                  return new JSONArray();
              }

              private List<VodItem> parseMovies(String raw) throws Exception {
                  List<VodItem> list = new ArrayList<>();
                  JSONArray arr = extractArray(raw);
                  for (int i = 0; i < arr.length(); i++) {
                      JSONObject obj = arr.optJSONObject(i);
                      if (obj == null) continue;
                      String url = obj.optString("url", "").trim();
                      if (url.isEmpty()) continue;

                      String id = obj.optString("id", String.valueOf(i + 1));
                      String title = obj.optString("title", "Movie " + (i + 1));
                      String poster = obj.optString("poster", "");
                      String year = obj.optString("year", "");
                      String rating = obj.optString("rating", "");
                      String ua = obj.optString("userAgent", "And$MyTV");

                      List<String> groups = new ArrayList<>();
                      JSONArray keys = obj.optJSONArray("keys");
                      if (keys != null) {
                          for (int k = 0; k < keys.length(); k++) {
                              String g = keys.optString(k, "").trim();
                              if (!g.isEmpty()) groups.add(g.toUpperCase(Locale.ROOT));
                          }
                      } else {
                          String grpStr = obj.optString("group", "");
                          addSplitGroups(groups, grpStr);
                      }

                      List<VodItem.SubtitleItem> subs = new ArrayList<>();
                      JSONArray subArr = obj.optJSONArray("subtitles");
                      if (subArr != null) {
                          for (int s = 0; s < subArr.length(); s++) {
                              JSONObject so = subArr.optJSONObject(s);
                              if (so == null) continue;
                              String su = so.optString("url", "").trim();
                              if (su.isEmpty()) continue;
                              String sl = so.optString("language", "Subtitle " + (s + 1));
                              subs.add(new VodItem.SubtitleItem(sl, su));
                          }
                      }

                      list.add(new VodItem(
                              false, id, title, poster, groups, year, rating, ua,
                              url, subs, 1, 1, "", ""
                      ));
                  }
                  return list;
              }

              private List<VodItem> parseSeries(String raw) throws Exception {
                  List<VodItem> list = new ArrayList<>();
                  JSONArray arr = extractArray(raw);
                  for (int i = 0; i < arr.length(); i++) {
                      JSONObject obj = arr.optJSONObject(i);
                      if (obj == null) continue;
                      String prefix = obj.optString("urlPrefix", "").trim();
                      if (prefix.isEmpty()) continue;

                      String id = obj.optString("id", String.valueOf(i + 1));
                      String title = obj.optString("title", "Series " + (i + 1));
                      String poster = obj.optString("poster", "");
                      String year = obj.optString("year", "");
                      String rating = obj.optString("rating", "");
                      String ua = obj.optString("userAgent", "And$MyTV");
                      int seasons = obj.optInt("seasons", 1);
                      int episodesCount = obj.optInt("episodesCount", 1);
                      String suffix = obj.optString("urlSuffix", ".mp4");

                      List<String> groups = new ArrayList<>();
                      addSplitGroups(groups, obj.optString("group", ""));
                      if (groups.isEmpty() && obj.optJSONArray("keys") != null) {
                          JSONArray keys = obj.optJSONArray("keys");
                          for (int k = 0; k < keys.length(); k++) {
                              String g = keys.optString(k, "").trim();
                              if (!g.isEmpty()) groups.add(g.toUpperCase(Locale.ROOT));
                          }
                      }

                      list.add(new VodItem(
                              true, id, title, poster, groups, year, rating, ua,
                              "", null, seasons, episodesCount, prefix, suffix
                      ));
                  }
                  return list;
              }

              private void addSplitGroups(List<String> out, String rawGroup) {
                  if (rawGroup == null || rawGroup.trim().isEmpty()) return;
                  String[] parts = rawGroup.split(",");
                  for (String p : parts) {
                      String clean = p.trim();
                      if (!clean.isEmpty()) out.add(clean.toUpperCase(Locale.ROOT));
                  }
              }

              private String downloadText(String urlStr) throws Exception {
                  HttpURLConnection conn = null;
                  BufferedReader reader = null;
                  try {
                      URL url = new URL(urlStr);
                      conn = (HttpURLConnection) url.openConnection();
                      conn.setInstanceFollowRedirects(true);
                      conn.setConnectTimeout(10_000);
                      conn.setReadTimeout(15_000);
                      conn.setRequestProperty("User-Agent", "STvPlus-Android");
                      conn.connect();

                      int code = conn.getResponseCode();
                      if (code < 200 || code >= 300) {
                          throw new RuntimeException("HTTP " + code);
                      }

                      reader = new BufferedReader(new InputStreamReader(conn.getInputStream(), StandardCharsets.UTF_8));
                      StringBuilder sb = new StringBuilder();
                      String line;
                      while ((line = reader.readLine()) != null) {
                          sb.append(line).append('\n');
                      }
                      return sb.toString();
                  } finally {
                      if (reader != null) try { reader.close(); } catch (Exception ignored) { }
                      if (conn != null) conn.disconnect();
                  }
              }

              private String readCache(String fileName) {
                  File file = new File(context.getCacheDir(), fileName);
                  if (!file.exists() || file.length() == 0) return null;
                  FileInputStream fis = null;
                  try {
                      fis = new FileInputStream(file);
                      byte[] buf = new byte[(int) file.length()];
                      int read = 0;
                      while (read < buf.length) {
                          int r = fis.read(buf, read, buf.length - read);
                          if (r < 0) break;
                          read += r;
                      }
                      return new String(buf, 0, read, StandardCharsets.UTF_8);
                  } catch (Exception e) {
                      return null;
                  } finally {
                      if (fis != null) try { fis.close(); } catch (Exception ignored) { }
                  }
              }

              private void writeCache(String fileName, String content) {
                  File file = new File(context.getCacheDir(), fileName);
                  FileOutputStream fos = null;
                  try {
                      fos = new FileOutputStream(file);
                      fos.write(content.getBytes(StandardCharsets.UTF_8));
                  } catch (Exception ignored) {
                  } finally {
                      if (fos != null) try { fos.close(); } catch (Exception ignored) { }
                  }
              }
          }
          EOF

          cat << 'EOF' > app/src/main/java/com/stvplus/player/ui/VodAdapter.java
          package com.stvplus.player.ui;

          import android.view.LayoutInflater;
          import android.view.View;
          import android.view.ViewGroup;
          import android.widget.ImageView;
          import android.widget.TextView;
          import androidx.annotation.NonNull;
          import androidx.recyclerview.widget.RecyclerView;
          import com.bumptech.glide.Glide;
          import com.stvplus.player.R;
          import com.stvplus.player.model.VodItem;
          import java.util.ArrayList;
          import java.util.List;

          public class VodAdapter extends RecyclerView.Adapter<VodAdapter.VH> {
              public interface OnItemClick {
                  void onClick(VodItem item);
              }

              private final List<VodItem> items = new ArrayList<>();
              private final OnItemClick listener;

              public VodAdapter(OnItemClick listener) {
                  this.listener = listener;
              }

              public void submitList(List<VodItem> newItems) {
                  items.clear();
                  if (newItems != null) items.addAll(newItems);
                  notifyDataSetChanged();
              }

              @NonNull
              @Override
              public VH onCreateViewHolder(@NonNull ViewGroup parent, int viewType) {
                  View v = LayoutInflater.from(parent.getContext()).inflate(R.layout.item_vod_card, parent, false);
                  return new VH(v);
              }

              @Override
              public void onBindViewHolder(@NonNull VH h, int position) {
                  VodItem item = items.get(position);
                  h.tvTitle.setText(item.title);

                  if (item.isSeries) {
                      String meta = (item.year.isEmpty() ? "" : item.year + " • ")
                              + item.seasons + " وەرز";
                      h.tvMeta.setText(meta);
                  } else {
                      String grp = item.getGroupsLabel();
                      h.tvMeta.setText(grp.isEmpty() ? "فیلم" : grp);
                  }

                  if (!item.rating.isEmpty()) {
                      h.tvBadge.setText("★ " + item.rating);
                      h.tvBadge.setVisibility(View.VISIBLE);
                  } else if (!item.isSeries && item.hasSubtitles()) {
                      h.tvBadge.setText("CC");
                      h.tvBadge.setVisibility(View.VISIBLE);
                  } else {
                      h.tvBadge.setVisibility(View.GONE);
                  }

                  if (!item.poster.isEmpty()) {
                      Glide.with(h.itemView.getContext())
                              .load(item.poster)
                              .override(300, 450)
                              .centerCrop()
                              .placeholder(android.R.drawable.ic_menu_gallery)
                              .error(android.R.drawable.ic_menu_report_image)
                              .into(h.ivPoster);
                  } else {
                      h.ivPoster.setImageResource(android.R.drawable.ic_menu_gallery);
                  }

                  h.itemView.setOnFocusChangeListener((v, hasFocus) -> {
                      float scale = hasFocus ? 1.06f : 1.0f;
                      v.animate().scaleX(scale).scaleY(scale).setDuration(120).start();
                  });

                  h.itemView.setOnClickListener(v -> {
                      if (listener != null) listener.onClick(item);
                  });
              }

              @Override
              public int getItemCount() {
                  return items.size();
              }

              static class VH extends RecyclerView.ViewHolder {
                  final ImageView ivPoster;
                  final TextView tvBadge;
                  final TextView tvTitle;
                  final TextView tvMeta;

                  VH(@NonNull View v) {
                      super(v);
                      ivPoster = v.findViewById(R.id.ivVodPoster);
                      tvBadge = v.findViewById(R.id.tvVodBadge);
                      tvTitle = v.findViewById(R.id.tvVodTitle);
                      tvMeta = v.findViewById(R.id.tvVodMeta);
                  }
              }
          }
          EOF

          cat << 'EOF' > app/src/main/java/com/stvplus/player/VodActivity.java
          package com.stvplus.player;

          import android.app.Dialog;
          import android.content.Intent;
          import android.content.SharedPreferences;
          import android.graphics.Color;
          import android.graphics.drawable.ColorDrawable;
          import android.os.Build;
          import android.os.Bundle;
          import android.text.Editable;
          import android.text.TextWatcher;
          import android.view.LayoutInflater;
          import android.view.View;
          import android.view.ViewGroup;
          import android.view.Window;
          import android.view.WindowManager;
          import android.widget.Button;
          import android.widget.EditText;
          import android.widget.ImageView;
          import android.widget.LinearLayout;
          import android.widget.ProgressBar;
          import android.widget.TextView;
          import android.widget.Toast;
          import androidx.annotation.NonNull;
          import androidx.appcompat.app.AppCompatActivity;
          import androidx.core.graphics.Insets;
          import androidx.core.view.ViewCompat;
          import androidx.core.view.WindowCompat;
          import androidx.core.view.WindowInsetsCompat;
          import androidx.core.view.WindowInsetsControllerCompat;
          import androidx.recyclerview.widget.GridLayoutManager;
          import androidx.recyclerview.widget.RecyclerView;
          import com.bumptech.glide.Glide;
          import com.stvplus.player.data.VodRepository;
          import com.stvplus.player.model.VodItem;
          import com.stvplus.player.ui.VodAdapter;
          import java.util.ArrayList;
          import java.util.LinkedHashSet;
          import java.util.List;
          import java.util.Locale;
          import java.util.Set;

          public class VodActivity extends AppCompatActivity {
              public static final String PREFS_VOD = "stv_vod_prefs";
              private static final String GRP_ALL = "هەمی";

              private VodRepository repository;
              private VodAdapter adapter;
              private SharedPreferences vodPrefs;

              private View vodRoot;
              private Button btnVodBack, btnTabMovies, btnTabSeries, btnVodRefresh;
              private EditText etVodSearch;
              private LinearLayout vodGroupsContainer;
              private RecyclerView rvVodGrid;
              private ProgressBar vodProgress;
              private TextView tvVodEmpty;

              private boolean showingSeries = false;
              private String selectedGroup = GRP_ALL;
              private final List<VodItem> currentItems = new ArrayList<>();
              private final List<VodItem> filteredItems = new ArrayList<>();
              private Dialog activeDialog = null;

              @Override
              protected void onCreate(Bundle savedInstanceState) {
                  super.onCreate(savedInstanceState);
                  enableFullscreen();
                  setContentView(R.layout.activity_vod);
                  hideSystemBars();

                  vodPrefs = getSharedPreferences(PREFS_VOD, MODE_PRIVATE);
                  repository = new VodRepository(this);
                  showingSeries = getIntent().getBooleanExtra("open_series", false);

                  bindViews();
                  applyCutoutPadding();
                  setupGrid();
                  setupListeners();
                  loadCurrentTab(false);
              }

              private void enableFullscreen() {
                  Window w = getWindow();
                  if (w == null) return;
                  w.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                  WindowCompat.setDecorFitsSystemWindows(w, false);
                  w.setStatusBarColor(Color.TRANSPARENT);
                  w.setNavigationBarColor(Color.TRANSPARENT);
                  if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                      WindowManager.LayoutParams lp = w.getAttributes();
                      lp.layoutInDisplayCutoutMode = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
                              ? WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                              : WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
                      w.setAttributes(lp);
                  }
              }

              private void hideSystemBars() {
                  Window w = getWindow();
                  if (w == null) return;
                  WindowInsetsControllerCompat c = WindowCompat.getInsetsController(w, w.getDecorView());
                  if (c != null) {
                      c.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                      c.hide(WindowInsetsCompat.Type.systemBars());
                  }
              }

              private void bindViews() {
                  vodRoot = findViewById(R.id.vodRoot);
                  btnVodBack = findViewById(R.id.btnVodBack);
                  btnTabMovies = findViewById(R.id.btnTabMovies);
                  btnTabSeries = findViewById(R.id.btnTabSeries);
                  btnVodRefresh = findViewById(R.id.btnVodRefresh);
                  etVodSearch = findViewById(R.id.etVodSearch);
                  vodGroupsContainer = findViewById(R.id.vodGroupsContainer);
                  rvVodGrid = findViewById(R.id.rvVodGrid);
                  vodProgress = findViewById(R.id.vodProgress);
                  tvVodEmpty = findViewById(R.id.tvVodEmpty);
              }

              private void applyCutoutPadding() {
                  final int basePad = dp(12);
                  ViewCompat.setOnApplyWindowInsetsListener(vodRoot, (v, insets) -> {
                      Insets cutout = insets.getInsets(WindowInsetsCompat.Type.displayCutout());
                      v.setPadding(
                              basePad + cutout.left,
                              basePad + cutout.top,
                              basePad + cutout.right,
                              basePad + cutout.bottom
                      );
                      return insets;
                  });
                  ViewCompat.requestApplyInsets(vodRoot);
              }

              private void setupGrid() {
                  float density = getResources().getDisplayMetrics().density;
                  int widthDp = (int) (getResources().getDisplayMetrics().widthPixels / density);
                  int span = Math.max(3, Math.min(7, widthDp / 145));
                  rvVodGrid.setLayoutManager(new GridLayoutManager(this, span));
                  rvVodGrid.setHasFixedSize(true);
                  adapter = new VodAdapter(item -> {
                      if (item.isSeries) {
                          showSeriesEpisodesDialog(item);
                      } else {
                          openMoviePlayer(item);
                      }
                  });
                  rvVodGrid.setAdapter(adapter);
              }

              private void setupListeners() {
                  btnVodBack.setOnClickListener(v -> finish());
                  btnTabMovies.setOnClickListener(v -> {
                      if (!showingSeries) return;
                      showingSeries = false;
                      selectedGroup = GRP_ALL;
                      etVodSearch.setText("");
                      loadCurrentTab(false);
                  });
                  btnTabSeries.setOnClickListener(v -> {
                      if (showingSeries) return;
                      showingSeries = true;
                      selectedGroup = GRP_ALL;
                      etVodSearch.setText("");
                      loadCurrentTab(false);
                  });
                  btnVodRefresh.setOnClickListener(v -> loadCurrentTab(true));

                  etVodSearch.addTextChangedListener(new TextWatcher() {
                      @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
                      @Override public void onTextChanged(CharSequence s, int start, int before, int count) {}
                      @Override public void afterTextChanged(Editable s) {
                          applyFilter();
                      }
                  });
              }

              private void loadCurrentTab(boolean forceRefresh) {
                  btnTabMovies.setActivated(!showingSeries);
                  btnTabSeries.setActivated(showingSeries);
                  vodProgress.setVisibility(View.VISIBLE);
                  tvVodEmpty.setVisibility(View.GONE);
                  currentItems.clear();
                  adapter.submitList(new ArrayList<>());

                  repository.fetch(showingSeries, forceRefresh, new VodRepository.Callback() {
                      @Override
                      public void onSuccess(List<VodItem> items, boolean fromCache) {
                          if (isFinishing() || isDestroyed()) return;
                          vodProgress.setVisibility(View.GONE);
                          currentItems.clear();
                          currentItems.addAll(items);
                          buildGroupChips();
                          applyFilter();
                          if (fromCache) {
                              Toast.makeText(VodActivity.this, "ژ کەشێ هاتە ڤەکرن (Refresh بۆ نووکرنێ)", Toast.LENGTH_SHORT).show();
                          }
                      }

                      @Override
                      public void onError(String message) {
                          if (isFinishing() || isDestroyed()) return;
                          vodProgress.setVisibility(View.GONE);
                          tvVodEmpty.setText(message);
                          tvVodEmpty.setVisibility(View.VISIBLE);
                          buildGroupChips();
                      }
                  });
              }

              private void buildGroupChips() {
                  vodGroupsContainer.removeAllViews();
                  Set<String> set = new LinkedHashSet<>();
                  set.add(GRP_ALL);
                  for (VodItem item : currentItems) {
                      for (String g : item.groups) {
                          if (!g.trim().isEmpty()) set.add(g.trim());
                      }
                  }
                  if (!set.contains(selectedGroup)) selectedGroup = GRP_ALL;

                  for (String grp : set) {
                      Button b = new Button(this);
                      LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                              LinearLayout.LayoutParams.WRAP_CONTENT, dp(32));
                      lp.setMarginEnd(dp(6));
                      b.setLayoutParams(lp);
                      b.setText(grp);
                      b.setAllCaps(false);
                      b.setTextSize(12f);
                      b.setTextColor(Color.WHITE);
                      b.setPadding(dp(12), 0, dp(12), 0);
                      b.setBackgroundResource(R.drawable.bg_group_item);
                      b.setFocusable(true);
                      b.setActivated(grp.equals(selectedGroup));
                      b.setOnClickListener(v -> {
                          selectedGroup = grp;
                          for (int i = 0; i < vodGroupsContainer.getChildCount(); i++) {
                              View child = vodGroupsContainer.getChildAt(i);
                              if (child instanceof Button) {
                                  child.setActivated(((Button) child).getText().toString().equals(selectedGroup));
                              }
                          }
                          applyFilter();
                      });
                      vodGroupsContainer.addView(b);
                  }
              }

              private void applyFilter() {
                  String q = etVodSearch.getText() == null ? "" : etVodSearch.getText().toString().trim().toLowerCase(Locale.ROOT);
                  filteredItems.clear();
                  for (VodItem item : currentItems) {
                      boolean matchGroup = GRP_ALL.equals(selectedGroup) || item.groups.contains(selectedGroup);
                      boolean matchQuery = q.isEmpty() || item.title.toLowerCase(Locale.ROOT).contains(q);
                      if (matchGroup && matchQuery) {
                          filteredItems.add(item);
                      }
                  }
                  adapter.submitList(filteredItems);
                  if (filteredItems.isEmpty()) {
                      tvVodEmpty.setText("چ تشت نەهاتنە دیتن");
                      tvVodEmpty.setVisibility(View.VISIBLE);
                  } else {
                      tvVodEmpty.setVisibility(View.GONE);
                  }
              }

              private void openMoviePlayer(VodItem item) {
                  Intent i = new Intent(this, VodPlayerActivity.class);
                  i.putExtra(VodPlayerActivity.EXTRA_IS_SERIES, false);
                  i.putExtra(VodPlayerActivity.EXTRA_UNIQUE_KEY, item.uniqueKey);
                  i.putExtra(VodPlayerActivity.EXTRA_TITLE, item.title);
                  i.putExtra(VodPlayerActivity.EXTRA_URL, item.url);
                  i.putExtra(VodPlayerActivity.EXTRA_UA, item.userAgent);
                  i.putStringArrayListExtra(VodPlayerActivity.EXTRA_SUB_LABELS, item.getSubtitleLabels());
                  i.putStringArrayListExtra(VodPlayerActivity.EXTRA_SUB_URLS, item.getSubtitleUrls());
                  startActivity(i);
              }

              private void openSeriesPlayer(VodItem item, int season, int episode) {
                  Intent i = new Intent(this, VodPlayerActivity.class);
                  i.putExtra(VodPlayerActivity.EXTRA_IS_SERIES, true);
                  i.putExtra(VodPlayerActivity.EXTRA_UNIQUE_KEY, item.uniqueKey);
                  i.putExtra(VodPlayerActivity.EXTRA_TITLE, item.title);
                  i.putExtra(VodPlayerActivity.EXTRA_PREFIX, item.urlPrefix);
                  i.putExtra(VodPlayerActivity.EXTRA_SUFFIX, item.urlSuffix);
                  i.putExtra(VodPlayerActivity.EXTRA_SEASONS, item.seasons);
                  i.putExtra(VodPlayerActivity.EXTRA_EPISODES, item.episodesCount);
                  i.putExtra(VodPlayerActivity.EXTRA_SEASON, season);
                  i.putExtra(VodPlayerActivity.EXTRA_EPISODE, episode);
                  i.putExtra(VodPlayerActivity.EXTRA_UA, item.userAgent);
                  startActivity(i);
              }

              private void showSeriesEpisodesDialog(VodItem series) {
                  dismissDialog();
                  Dialog dialog = new Dialog(this);
                  dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
                  View view = LayoutInflater.from(this).inflate(R.layout.dialog_series_episodes, null);
                  dialog.setContentView(view);

                  Window w = dialog.getWindow();
                  if (w != null) {
                      w.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
                      int maxW = Math.min(dp(640), getResources().getDisplayMetrics().widthPixels - dp(40));
                      int maxH = Math.min(dp(460), getResources().getDisplayMetrics().heightPixels - dp(40));
                      w.setLayout(maxW, maxH);
                      w.setDimAmount(0.75f);
                  }

                  ImageView ivPoster = view.findViewById(R.id.ivSeriesDialogPoster);
                  TextView tvTitle = view.findViewById(R.id.tvSeriesDialogTitle);
                  TextView tvMeta = view.findViewById(R.id.tvSeriesDialogMeta);
                  LinearLayout llSeasons = view.findViewById(R.id.llSeasons);
                  RecyclerView rvEpisodes = view.findViewById(R.id.rvEpisodes);
                  Button btnClose = view.findViewById(R.id.btnSeriesDialogClose);

                  tvTitle.setText(series.title);
                  String meta = (series.year.isEmpty() ? "" : series.year + " • ")
                          + (series.rating.isEmpty() ? "" : "★ " + series.rating + " • ")
                          + series.seasons + " وەرز • " + series.episodesCount + " خەلەک";
                  tvMeta.setText(meta);

                  if (!series.poster.isEmpty()) {
                      Glide.with(this).load(series.poster).override(180, 260).centerCrop().into(ivPoster);
                  }

                  final int lastSeason = Math.max(1, Math.min(series.seasons,
                          vodPrefs.getInt("last_s_" + series.uniqueKey, 1)));
                  final int lastEpisode = Math.max(1, Math.min(series.episodesCount,
                          vodPrefs.getInt("last_e_" + series.uniqueKey, 1)));
                  final int[] activeSeason = { lastSeason };

                  rvEpisodes.setLayoutManager(new GridLayoutManager(this, 4));
                  final EpisodeAdapter epAdapter = new EpisodeAdapter(series.episodesCount, lastSeason, lastEpisode, ep -> {
                      dismissDialog();
                      openSeriesPlayer(series, activeSeason[0], ep);
                  });
                  epAdapter.setSelectedSeason(lastSeason);
                  rvEpisodes.setAdapter(epAdapter);

                  for (int s = 1; s <= series.seasons; s++) {
                      final int seasonNum = s;
                      Button sb = new Button(this);
                      LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                              LinearLayout.LayoutParams.WRAP_CONTENT, dp(34));
                      lp.setMarginEnd(dp(8));
                      sb.setLayoutParams(lp);
                      sb.setText("وەرز " + s);
                      sb.setAllCaps(false);
                      sb.setTextSize(12f);
                      sb.setTextColor(Color.WHITE);
                      sb.setPadding(dp(14), 0, dp(14), 0);
                      sb.setBackgroundResource(R.drawable.bg_group_item);
                      sb.setFocusable(true);
                      sb.setActivated(s == lastSeason);
                      sb.setOnClickListener(v -> {
                          activeSeason[0] = seasonNum;
                          for (int i = 0; i < llSeasons.getChildCount(); i++) {
                              View ch = llSeasons.getChildAt(i);
                              ch.setActivated((i + 1) == seasonNum);
                          }
                          epAdapter.setSelectedSeason(seasonNum);
                      });
                      llSeasons.addView(sb);
                  }

                  btnClose.setOnClickListener(v -> dismissDialog());
                  dialog.setOnDismissListener(d -> {
                      if (activeDialog == dialog) activeDialog = null;
                      hideSystemBars();
                  });

                  activeDialog = dialog;
                  dialog.show();
                  rvEpisodes.post(() -> {
                      int target = Math.max(0, lastEpisode - 1);
                      rvEpisodes.scrollToPosition(target);
                      rvEpisodes.post(() -> {
                          RecyclerView.ViewHolder vh = rvEpisodes.findViewHolderForAdapterPosition(target);
                          if (vh != null) vh.itemView.requestFocus();
                      });
                  });
              }

              private void dismissDialog() {
                  if (activeDialog != null) {
                      try { if (activeDialog.isShowing()) activeDialog.dismiss(); } catch (Exception ignored) {}
                      activeDialog = null;
                  }
              }

              private int dp(int value) {
                  return Math.round(value * getResources().getDisplayMetrics().density);
              }

              @Override
              protected void onResume() {
                  super.onResume();
                  hideSystemBars();
              }

              @Override
              protected void onDestroy() {
                  super.onDestroy();
                  dismissDialog();
                  repository.shutdown();
              }

              private static class EpisodeAdapter extends RecyclerView.Adapter<EpisodeAdapter.EVH> {
                  interface OnEpClick { void onPick(int episode); }

                  private final int count;
                  private final int lastSeason;
                  private final int lastEpisode;
                  private int currentSeason = 1;
                  private final OnEpClick listener;

                  EpisodeAdapter(int count, int lastSeason, int lastEpisode, OnEpClick listener) {
                      this.count = count;
                      this.lastSeason = lastSeason;
                      this.lastEpisode = lastEpisode;
                      this.listener = listener;
                  }

                  void setSelectedSeason(int season) {
                      this.currentSeason = season;
                      notifyDataSetChanged();
                  }

                  @NonNull
                  @Override
                  public EVH onCreateViewHolder(@NonNull ViewGroup parent, int viewType) {
                      View v = LayoutInflater.from(parent.getContext()).inflate(R.layout.item_episode, parent, false);
                      return new EVH(v);
                  }

                  @Override
                  public void onBindViewHolder(@NonNull EVH h, int position) {
                      final int ep = position + 1;
                      String label = String.format(Locale.ROOT, "خەلەک %02d", ep);
                      boolean isLast = (currentSeason == lastSeason && ep == lastEpisode);
                      h.tvEp.setText(isLast ? (label + " •") : label);
                      h.itemView.setActivated(isLast);
                      h.itemView.setOnClickListener(v -> {
                          if (listener != null) listener.onPick(ep);
                      });
                  }

                  @Override
                  public int getItemCount() {
                      return count;
                  }

                  static class EVH extends RecyclerView.ViewHolder {
                      final TextView tvEp;
                      EVH(@NonNull View v) {
                          super(v);
                          tvEp = v.findViewById(R.id.tvEpTitle);
                      }
                  }
              }
          }
          EOF

          cat << 'EOF' > app/src/main/java/com/stvplus/player/VodPlayerActivity.java
          package com.stvplus.player;

          import android.app.Dialog;
          import android.content.Intent;
          import android.content.SharedPreferences;
          import android.graphics.Color;
          import android.graphics.drawable.ColorDrawable;
          import android.net.Uri;
          import android.os.Build;
          import android.os.Bundle;
          import android.os.Handler;
          import android.os.Looper;
          import android.util.TypedValue;
          import android.view.KeyEvent;
          import android.view.LayoutInflater;
          import android.view.View;
          import android.view.Window;
          import android.view.WindowManager;
          import android.widget.Button;
          import android.widget.LinearLayout;
          import android.widget.ProgressBar;
          import android.widget.SeekBar;
          import android.widget.TextView;
          import android.widget.Toast;
          import androidx.annotation.NonNull;
          import androidx.annotation.OptIn;
          import androidx.appcompat.app.AppCompatActivity;
          import androidx.core.graphics.Insets;
          import androidx.core.view.ViewCompat;
          import androidx.core.view.WindowCompat;
          import androidx.core.view.WindowInsetsCompat;
          import androidx.core.view.WindowInsetsControllerCompat;
          import androidx.media3.common.AudioAttributes;
          import androidx.media3.common.C;
          import androidx.media3.common.Format;
          import androidx.media3.common.MediaItem;
          import androidx.media3.common.MimeTypes;
          import androidx.media3.common.PlaybackException;
          import androidx.media3.common.Player;
          import androidx.media3.common.TrackSelectionOverride;
          import androidx.media3.common.Tracks;
          import androidx.media3.common.util.UnstableApi;
          import androidx.media3.datasource.DefaultHttpDataSource;
          import androidx.media3.exoplayer.DefaultLoadControl;
          import androidx.media3.exoplayer.DefaultRenderersFactory;
          import androidx.media3.exoplayer.ExoPlayer;
          import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;
          import androidx.media3.ui.AspectRatioFrameLayout;
          import androidx.media3.ui.CaptionStyleCompat;
          import androidx.media3.ui.PlayerView;
          import androidx.media3.ui.SubtitleView;
          import java.util.ArrayList;
          import java.util.Collections;
          import java.util.LinkedHashMap;
          import java.util.List;
          import java.util.Locale;
          import java.util.Map;

          @OptIn(markerClass = UnstableApi.class)
          public class VodPlayerActivity extends AppCompatActivity {
              public static final String EXTRA_IS_SERIES = "is_series";
              public static final String EXTRA_UNIQUE_KEY = "unique_key";
              public static final String EXTRA_TITLE = "title";
              public static final String EXTRA_URL = "url";
              public static final String EXTRA_UA = "user_agent";
              public static final String EXTRA_SUB_LABELS = "sub_labels";
              public static final String EXTRA_SUB_URLS = "sub_urls";
              public static final String EXTRA_PREFIX = "url_prefix";
              public static final String EXTRA_SUFFIX = "url_suffix";
              public static final String EXTRA_SEASONS = "seasons";
              public static final String EXTRA_EPISODES = "episodes";
              public static final String EXTRA_SEASON = "season";
              public static final String EXTRA_EPISODE = "episode";

              private static final long SEEK_STEP_MS = 10_000L;
              private static final int[] RESIZE_MODES = {
                      AspectRatioFrameLayout.RESIZE_MODE_FIT,
                      AspectRatioFrameLayout.RESIZE_MODE_FILL,
                      AspectRatioFrameLayout.RESIZE_MODE_ZOOM
              };
              private static final String[] RESIZE_LABELS = { "FIT", "FILL", "ZOOM" };

              private static class OptionItem {
                  final String label;
                  final boolean selected;
                  final Runnable action;

                  OptionItem(String label, boolean selected, Runnable action) {
                      this.label = label;
                      this.selected = selected;
                      this.action = action;
                  }
              }

              private SharedPreferences prefs;
              private ExoPlayer player;
              private PlayerView playerView;
              private ProgressBar progressBar;
              private View controlsOverlay;
              private TextView tvTitle, tvSub, tvCurTime, tvTotalTime;
              private SeekBar seekBar;
              private Button btnBack, btnPrevEp, btnRew, btnPlayPause, btnFwd, btnNextEp;
              private Button btnSub, btnAudio, btnQuality, btnFit;

              private boolean isSeries = false;
              private String uniqueKey = "";
              private String title = "";
              private String movieUrl = "";
              private String userAgent = "And$MyTV";
              private ArrayList<String> subLabels = new ArrayList<>();
              private ArrayList<String> subUrls = new ArrayList<>();

              private String urlPrefix = "";
              private String urlSuffix = ".mp4";
              private int seasons = 1;
              private int episodesCount = 1;
              private int curSeason = 1;
              private int curEpisode = 1;

              private int resizeIndex = 0;
              private boolean seeking = false;
              private boolean resumeApplied = false;
              private Dialog activeDialog = null;

              private final Handler handler = new Handler(Looper.getMainLooper());
              private final Runnable hideControlsTask = () -> {
                  if (activeDialog == null && !seeking) {
                      controlsOverlay.setVisibility(View.GONE);
                  }
              };
              private final Runnable progressTickTask = new Runnable() {
                  @Override
                  public void run() {
                      if (player != null && !seeking) {
                          long dur = player.getDuration();
                          long pos = player.getCurrentPosition();
                          if (dur > 0 && dur != C.TIME_UNSET) {
                              int durSec = (int) (dur / 1000L);
                              int posSec = (int) Math.min(durSec, Math.max(0L, pos / 1000L));
                              seekBar.setMax(Math.max(1, durSec));
                              seekBar.setProgress(posSec);
                              tvCurTime.setText(formatTime(pos));
                              tvTotalTime.setText(formatTime(dur));
                          } else {
                              tvCurTime.setText(formatTime(pos));
                          }
                      }
                      if (controlsOverlay.getVisibility() == View.VISIBLE) {
                          handler.postDelayed(this, 1000L);
                      }
                  }
              };

              @Override
              protected void onCreate(Bundle savedInstanceState) {
                  super.onCreate(savedInstanceState);
                  enableFullscreen();
                  setContentView(R.layout.activity_vod_player);
                  hideSystemBars();

                  prefs = getSharedPreferences(VodActivity.PREFS_VOD, MODE_PRIVATE);
                  readExtras(getIntent());
                  bindViews();
                  applyCutoutPadding();
                  setupSubtitleStyle();
                  setupListeners();
                  updateHeader();
              }

              private void enableFullscreen() {
                  Window w = getWindow();
                  if (w == null) return;
                  w.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                  WindowCompat.setDecorFitsSystemWindows(w, false);
                  w.setStatusBarColor(Color.TRANSPARENT);
                  w.setNavigationBarColor(Color.TRANSPARENT);
                  if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                      WindowManager.LayoutParams lp = w.getAttributes();
                      lp.layoutInDisplayCutoutMode = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
                              ? WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                              : WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
                      w.setAttributes(lp);
                  }
              }

              private void hideSystemBars() {
                  Window w = getWindow();
                  if (w == null) return;
                  WindowInsetsControllerCompat c = WindowCompat.getInsetsController(w, w.getDecorView());
                  if (c != null) {
                      c.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                      c.hide(WindowInsetsCompat.Type.systemBars());
                  }
              }

              private void readExtras(Intent i) {
                  isSeries = i.getBooleanExtra(EXTRA_IS_SERIES, false);
                  uniqueKey = safe(i.getStringExtra(EXTRA_UNIQUE_KEY));
                  title = safe(i.getStringExtra(EXTRA_TITLE));
                  movieUrl = safe(i.getStringExtra(EXTRA_URL));
                  String ua = i.getStringExtra(EXTRA_UA);
                  userAgent = (ua == null || ua.trim().isEmpty()) ? "And$MyTV" : ua.trim();

                  ArrayList<String> sl = i.getStringArrayListExtra(EXTRA_SUB_LABELS);
                  ArrayList<String> su = i.getStringArrayListExtra(EXTRA_SUB_URLS);
                  subLabels = sl != null ? sl : new ArrayList<>();
                  subUrls = su != null ? su : new ArrayList<>();

                  urlPrefix = safe(i.getStringExtra(EXTRA_PREFIX));
                  String suf = i.getStringExtra(EXTRA_SUFFIX);
                  urlSuffix = (suf == null) ? ".mp4" : suf.trim();
                  seasons = Math.max(1, i.getIntExtra(EXTRA_SEASONS, 1));
                  episodesCount = Math.max(1, i.getIntExtra(EXTRA_EPISODES, 1));
                  curSeason = Math.max(1, i.getIntExtra(EXTRA_SEASON, 1));
                  curEpisode = Math.max(1, i.getIntExtra(EXTRA_EPISODE, 1));
              }

              private String safe(String s) {
                  return s == null ? "" : s.trim();
              }

              private void bindViews() {
                  playerView = findViewById(R.id.vodPlayerView);
                  progressBar = findViewById(R.id.vodPlayerProgress);
                  controlsOverlay = findViewById(R.id.vodControlsOverlay);
                  tvTitle = findViewById(R.id.tvVodPlayerTitle);
                  tvSub = findViewById(R.id.tvVodPlayerSub);
                  tvCurTime = findViewById(R.id.tvVodCurTime);
                  tvTotalTime = findViewById(R.id.tvVodTotalTime);
                  seekBar = findViewById(R.id.vodSeekBar);
                  btnBack = findViewById(R.id.btnVodBackPlayer);
                  btnPrevEp = findViewById(R.id.btnVodPrevEp);
                  btnRew = findViewById(R.id.btnVodRew);
                  btnPlayPause = findViewById(R.id.btnVodPlayPause);
                  btnFwd = findViewById(R.id.btnVodFwd);
                  btnNextEp = findViewById(R.id.btnVodNextEp);
                  btnSub = findViewById(R.id.btnVodSub);
                  btnAudio = findViewById(R.id.btnVodAudio);
                  btnQuality = findViewById(R.id.btnVodQuality);
                  btnFit = findViewById(R.id.btnVodFit);

                  playerView.setResizeMode(RESIZE_MODES[resizeIndex]);
                  btnFit.setText(RESIZE_LABELS[resizeIndex]);
              }

              private void applyCutoutPadding() {
                  final int pad = Math.round(16 * getResources().getDisplayMetrics().density);
                  ViewCompat.setOnApplyWindowInsetsListener(controlsOverlay, (v, insets) -> {
                      Insets cutout = insets.getInsets(WindowInsetsCompat.Type.displayCutout());
                      v.setPadding(pad + cutout.left, pad + cutout.top, pad + cutout.right, pad + cutout.bottom);
                      return insets;
                  });
                  ViewCompat.requestApplyInsets(controlsOverlay);
              }

              private void setupSubtitleStyle() {
                  SubtitleView subView = playerView.getSubtitleView();
                  if (subView != null) {
                      CaptionStyleCompat style = new CaptionStyleCompat(
                              Color.WHITE,
                              Color.argb(150, 0, 0, 0),
                              Color.TRANSPARENT,
                              CaptionStyleCompat.EDGE_TYPE_OUTLINE,
                              Color.BLACK,
                              null
                      );
                      subView.setStyle(style);
                      subView.setFixedTextSize(TypedValue.COMPLEX_UNIT_SP, 20f);
                      subView.setBottomPaddingFraction(0.08f);
                  }
              }

              private void setupListeners() {
                  playerView.setOnClickListener(v -> {
                      if (controlsOverlay.getVisibility() == View.VISIBLE) {
                          hideControls();
                      } else {
                          showControls(true);
                      }
                  });

                  btnBack.setOnClickListener(v -> finish());
                  btnPlayPause.setOnClickListener(v -> {
                      togglePlayPause();
                      showControls(false);
                  });
                  btnRew.setOnClickListener(v -> {
                      seekBy(-SEEK_STEP_MS);
                      showControls(false);
                  });
                  btnFwd.setOnClickListener(v -> {
                      seekBy(SEEK_STEP_MS);
                      showControls(false);
                  });
                  btnPrevEp.setOnClickListener(v -> switchEpisode(-1));
                  btnNextEp.setOnClickListener(v -> switchEpisode(1));
                  btnSub.setOnClickListener(v -> openSubtitlePicker());
                  btnAudio.setOnClickListener(v -> openAudioPicker());
                  btnQuality.setOnClickListener(v -> openQualityPicker());
                  btnFit.setOnClickListener(v -> {
                      resizeIndex = (resizeIndex + 1) % RESIZE_MODES.length;
                      playerView.setResizeMode(RESIZE_MODES[resizeIndex]);
                      btnFit.setText(RESIZE_LABELS[resizeIndex]);
                      showControls(false);
                  });

                  seekBar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
                      @Override
                      public void onProgressChanged(SeekBar sb, int progress, boolean fromUser) {
                          if (fromUser) {
                              tvCurTime.setText(formatTime(progress * 1000L));
                          }
                      }

                      @Override
                      public void onStartTrackingTouch(SeekBar sb) {
                          seeking = true;
                          handler.removeCallbacks(hideControlsTask);
                      }

                      @Override
                      public void onStopTrackingTouch(SeekBar sb) {
                          seeking = false;
                          if (player != null) {
                              player.seekTo(sb.getProgress() * 1000L);
                          }
                          showControls(false);
                      }
                  });
              }

              private void updateHeader() {
                  tvTitle.setText(title);
                  if (isSeries) {
                      tvSub.setText(String.format(Locale.ROOT, "وەرز %d • خەلەک %02d", curSeason, curEpisode));
                      btnPrevEp.setVisibility(View.VISIBLE);
                      btnNextEp.setVisibility(View.VISIBLE);
                      prefs.edit()
                              .putInt("last_s_" + uniqueKey, curSeason)
                              .putInt("last_e_" + uniqueKey, curEpisode)
                              .apply();
                  } else {
                      tvSub.setText("فیلم");
                      btnPrevEp.setVisibility(View.GONE);
                      btnNextEp.setVisibility(View.GONE);
                  }
              }

              private String currentStreamUrl() {
                  if (!isSeries) return movieUrl;
                  String prefix = urlPrefix;
                  String epStr = String.format(Locale.ROOT, "%02d", curEpisode);
                  String sStr = String.format(Locale.ROOT, "%02d", curSeason);
                  if (prefix.matches("(?i).*S\\d{1,2}E$")) {
                      prefix = prefix.replaceAll("(?i)S\\d{1,2}E$", "S" + sStr + "E");
                  }
                  return prefix + epStr + urlSuffix;
              }

              private String resumeKey() {
                  return isSeries ? (uniqueKey + "_S" + curSeason + "E" + curEpisode) : uniqueKey;
              }

              private void savePosition(boolean reset) {
                  if (uniqueKey.isEmpty()) return;
                  if (reset) {
                      prefs.edit().remove("pos_" + resumeKey()).apply();
                      return;
                  }
                  if (player == null) return;
                  long pos = player.getCurrentPosition();
                  long dur = player.getDuration();
                  if (pos > 10_000L && (dur <= 0 || dur == C.TIME_UNSET || pos < (long) (dur * 0.95))) {
                      prefs.edit().putLong("pos_" + resumeKey(), pos).apply();
                  }
              }

              private void initAndPlay() {
                  releasePlayer();
                  resumeApplied = false;
                  String url = currentStreamUrl();
                  if (url.isEmpty()) {
                      Toast.makeText(this, "لینکێ ڤیدیۆیێ بەردەست نینە", Toast.LENGTH_LONG).show();
                      return;
                  }

                  DefaultLoadControl loadControl = new DefaultLoadControl.Builder()
                          .setBufferDurationsMs(8_000, 30_000, 1_500, 3_000)
                          .build();

                  DefaultRenderersFactory renderersFactory = new DefaultRenderersFactory(this)
                          .setEnableDecoderFallback(true)
                          .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON);

                  AudioAttributes attrs = new AudioAttributes.Builder()
                          .setUsage(C.USAGE_MEDIA)
                          .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                          .build();

                  player = new ExoPlayer.Builder(this, renderersFactory)
                          .setLoadControl(loadControl)
                          .setAudioAttributes(attrs, true)
                          .build();
                  playerView.setPlayer(player);

                  player.addListener(new Player.Listener() {
                      @Override
                      public void onPlaybackStateChanged(int state) {
                          if (state == Player.STATE_BUFFERING) {
                              progressBar.setVisibility(View.VISIBLE);
                          } else if (state == Player.STATE_READY) {
                              progressBar.setVisibility(View.GONE);
                              updatePlayPauseLabel();
                              if (!resumeApplied) {
                                  resumeApplied = true;
                                  long saved = prefs.getLong("pos_" + resumeKey(), 0L);
                                  long dur = player.getDuration();
                                  if (saved > 10_000L && (dur <= 0 || dur == C.TIME_UNSET || saved < (long) (dur * 0.95))) {
                                      player.seekTo(saved);
                                      Toast.makeText(VodPlayerActivity.this,
                                              "بەردەوامبوون ژ " + formatTime(saved), Toast.LENGTH_SHORT).show();
                                  }
                              }
                          } else if (state == Player.STATE_ENDED) {
                              progressBar.setVisibility(View.GONE);
                              savePosition(true);
                              if (isSeries) {
                                  switchEpisode(1);
                              } else {
                                  showControls(true);
                              }
                          }
                      }

                      @Override
                      public void onIsPlayingChanged(boolean isPlaying) {
                          updatePlayPauseLabel();
                      }

                      @Override
                      public void onPlayerError(@NonNull PlaybackException error) {
                          progressBar.setVisibility(View.GONE);
                          Toast.makeText(VodPlayerActivity.this,
                                  "خەلەتی د پەخشێ دا: " + error.getErrorCodeName(), Toast.LENGTH_LONG).show();
                          showControls(true);
                      }
                  });

                  DefaultHttpDataSource.Factory httpFactory = new DefaultHttpDataSource.Factory()
                          .setUserAgent(userAgent)
                          .setAllowCrossProtocolRedirects(true)
                          .setConnectTimeoutMs(10_000)
                          .setReadTimeoutMs(15_000);

                  List<MediaItem.SubtitleConfiguration> subConfigs = new ArrayList<>();
                  if (!isSeries) {
                      for (int i = 0; i < subUrls.size(); i++) {
                          String su = subUrls.get(i);
                          if (su == null || su.trim().isEmpty()) continue;
                          String lang = (i < subLabels.size() && !subLabels.get(i).trim().isEmpty())
                                  ? subLabels.get(i).trim() : ("Subtitle " + (i + 1));
                          String mime = su.toLowerCase(Locale.ROOT).contains(".vtt")
                                  ? MimeTypes.TEXT_VTT : MimeTypes.APPLICATION_SUBRIP;
                          subConfigs.add(new MediaItem.SubtitleConfiguration.Builder(Uri.parse(su.trim()))
                                  .setMimeType(mime)
                                  .setLanguage(lang)
                                  .setLabel(lang)
                                  .setSelectionFlags(i == 0 ? C.SELECTION_FLAG_DEFAULT : 0)
                                  .build());
                      }
                  }

                  MediaItem mediaItem = new MediaItem.Builder()
                          .setUri(Uri.parse(url))
                          .setSubtitleConfigurations(subConfigs)
                          .build();

                  DefaultMediaSourceFactory factory = new DefaultMediaSourceFactory(httpFactory);
                  progressBar.setVisibility(View.VISIBLE);
                  player.setMediaSource(factory.createMediaSource(mediaItem));
                  player.prepare();
                  player.setPlayWhenReady(true);
                  showControls(true);
              }

              private void switchEpisode(int delta) {
                  if (!isSeries) return;
                  savePosition(false);
                  int nextEp = curEpisode + delta;
                  int nextS = curSeason;
                  if (nextEp > episodesCount) {
                      if (curSeason < seasons) {
                          nextS = curSeason + 1;
                          nextEp = 1;
                      } else {
                          Toast.makeText(this, "دوماهی خەلەک بوو", Toast.LENGTH_SHORT).show();
                          return;
                      }
                  } else if (nextEp < 1) {
                      if (curSeason > 1) {
                          nextS = curSeason - 1;
                          nextEp = episodesCount;
                      } else {
                          Toast.makeText(this, "خەلەکا ئێکێ یە", Toast.LENGTH_SHORT).show();
                          return;
                      }
                  }
                  curSeason = nextS;
                  curEpisode = nextEp;
                  updateHeader();
                  initAndPlay();
              }

              private void togglePlayPause() {
                  if (player == null) return;
                  if (player.isPlaying()) {
                      player.pause();
                  } else {
                      player.play();
                  }
                  updatePlayPauseLabel();
              }

              private void updatePlayPauseLabel() {
                  if (player != null && player.isPlaying()) {
                      btnPlayPause.setText("❚❚ راوەستان");
                  } else {
                      btnPlayPause.setText("▶ دەستپێکرن");
                  }
              }

              private void seekBy(long deltaMs) {
                  if (player == null) return;
                  long dur = player.getDuration();
                  long target = Math.max(0L, player.getCurrentPosition() + deltaMs);
                  if (dur > 0 && dur != C.TIME_UNSET) {
                      target = Math.min(dur, target);
                  }
                  player.seekTo(target);
                  tvCurTime.setText(formatTime(target));
              }

              private void showControls(boolean focusPlay) {
                  controlsOverlay.setVisibility(View.VISIBLE);
                  handler.removeCallbacks(progressTickTask);
                  handler.post(progressTickTask);
                  handler.removeCallbacks(hideControlsTask);
                  if (activeDialog == null && !seeking) {
                      handler.postDelayed(hideControlsTask, 7_000L);
                  }
                  if (focusPlay) {
                      btnPlayPause.post(btnPlayPause::requestFocus);
                  }
              }

              private void hideControls() {
                  handler.removeCallbacks(hideControlsTask);
                  handler.removeCallbacks(progressTickTask);
                  controlsOverlay.setVisibility(View.GONE);
                  hideSystemBars();
              }

              private void openSubtitlePicker() {
                  if (player == null) return;
                  List<OptionItem> items = new ArrayList<>();
                  boolean textDisabled = player.getTrackSelectionParameters().disabledTrackTypes.contains(C.TRACK_TYPE_TEXT);

                  items.add(new OptionItem("بەتاڵ (Off)", textDisabled, () -> {
                      player.setTrackSelectionParameters(
                              player.getTrackSelectionParameters().buildUpon()
                                      .clearOverridesOfType(C.TRACK_TYPE_TEXT)
                                      .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                                      .build()
                      );
                      Toast.makeText(this, "ژێرنڤیس هاتە گرتن", Toast.LENGTH_SHORT).show();
                  }));

                  Tracks tracks = player.getCurrentTracks();
                  int subIdx = 1;
                  for (Tracks.Group group : tracks.getGroups()) {
                      if (group.getType() != C.TRACK_TYPE_TEXT) continue;
                      for (int i = 0; i < group.length; i++) {
                          final int trackIndex = i;
                          final Tracks.Group g = group;
                          Format fmt = group.getTrackFormat(i);
                          String label = (fmt.label != null && !fmt.label.trim().isEmpty())
                                  ? fmt.label
                                  : (fmt.language != null && !fmt.language.trim().isEmpty() ? fmt.language : ("Subtitle " + subIdx));
                          subIdx++;
                          boolean selected = !textDisabled && group.isTrackSelected(i);
                          items.add(new OptionItem(label, selected, () -> {
                              player.setTrackSelectionParameters(
                                      player.getTrackSelectionParameters().buildUpon()
                                              .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
                                              .clearOverridesOfType(C.TRACK_TYPE_TEXT)
                                              .addOverride(new TrackSelectionOverride(g.getMediaTrackGroup(), trackIndex))
                                              .build()
                              );
                              Toast.makeText(this, "ژێرنڤیس: " + label, Toast.LENGTH_SHORT).show();
                          }));
                      }
                  }

                  if (items.size() == 1) {
                      Toast.makeText(this, "هیچ ژێرنڤیسەک بەردەست نینە", Toast.LENGTH_SHORT).show();
                      return;
                  }
                  showOptionDialog("ژێرنڤیس (CC)", items);
              }

              private void openAudioPicker() {
                  if (player == null) return;
                  List<OptionItem> items = new ArrayList<>();
                  Tracks tracks = player.getCurrentTracks();
                  int idx = 1;
                  for (Tracks.Group group : tracks.getGroups()) {
                      if (group.getType() != C.TRACK_TYPE_AUDIO) continue;
                      for (int i = 0; i < group.length; i++) {
                          final int trackIndex = i;
                          final Tracks.Group g = group;
                          Format fmt = group.getTrackFormat(i);
                          String label = (fmt.label != null && !fmt.label.trim().isEmpty())
                                  ? fmt.label
                                  : (fmt.language != null && !fmt.language.trim().isEmpty() ? fmt.language : ("Audio " + idx));
                          idx++;
                          items.add(new OptionItem(label, group.isTrackSelected(i), () -> {
                              player.setTrackSelectionParameters(
                                      player.getTrackSelectionParameters().buildUpon()
                                              .clearOverridesOfType(C.TRACK_TYPE_AUDIO)
                                              .addOverride(new TrackSelectionOverride(g.getMediaTrackGroup(), trackIndex))
                                              .build()
                              );
                              Toast.makeText(this, "دەنگ: " + label, Toast.LENGTH_SHORT).show();
                          }));
                      }
                  }
                  if (items.isEmpty()) {
                      Toast.makeText(this, "هیچ دەنگەکێ دی نەهاتە دیتن", Toast.LENGTH_SHORT).show();
                      return;
                  }
                  showOptionDialog("هەڵبژارتنا دەنگی", items);
              }

              private void openQualityPicker() {
                  if (player == null) return;
                  Map<Integer, OptionItem> byHeight = new LinkedHashMap<>();
                  boolean hasManual = !player.getTrackSelectionParameters().overrides.isEmpty();

                  Tracks tracks = player.getCurrentTracks();
                  for (Tracks.Group group : tracks.getGroups()) {
                      if (group.getType() != C.TRACK_TYPE_VIDEO) continue;
                      for (int i = 0; i < group.length; i++) {
                          if (!group.isTrackSupported(i)) continue;
                          Format fmt = group.getTrackFormat(i);
                          if (fmt.height <= 0) continue;
                          final int trackIndex = i;
                          final Tracks.Group g = group;
                          final String label = fmt.height + "p";
                          if (!byHeight.containsKey(fmt.height)) {
                              boolean selected = hasManual && group.isTrackSelected(i);
                              byHeight.put(fmt.height, new OptionItem(label, selected, () -> {
                                  player.setTrackSelectionParameters(
                                          player.getTrackSelectionParameters().buildUpon()
                                                  .clearOverridesOfType(C.TRACK_TYPE_VIDEO)
                                                  .addOverride(new TrackSelectionOverride(g.getMediaTrackGroup(), trackIndex))
                                                  .build()
                                  );
                                  Toast.makeText(this, "کوالیتی: " + label, Toast.LENGTH_SHORT).show();
                              }));
                          }
                      }
                  }

                  List<Integer> heights = new ArrayList<>(byHeight.keySet());
                  Collections.sort(heights, Collections.reverseOrder());

                  List<OptionItem> items = new ArrayList<>();
                  items.add(new OptionItem("Auto", !hasManual, () -> {
                      player.setTrackSelectionParameters(
                              player.getTrackSelectionParameters().buildUpon()
                                      .clearOverridesOfType(C.TRACK_TYPE_VIDEO)
                                      .build()
                      );
                      Toast.makeText(this, "کوالیتی: Auto", Toast.LENGTH_SHORT).show();
                  }));
                  for (Integer h : heights) items.add(byHeight.get(h));

                  if (items.size() <= 2) {
                      Toast.makeText(this, "ئەڤ ڤیدیۆیە تەنێ ئێک کوالیتی هەیە", Toast.LENGTH_SHORT).show();
                      return;
                  }
                  showOptionDialog("هەڵبژارتنا کوالیتیێ", items);
              }

              private void showOptionDialog(String titleText, List<OptionItem> items) {
                  dismissDialog();
                  handler.removeCallbacks(hideControlsTask);

                  Dialog dialog = new Dialog(this);
                  dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
                  View view = LayoutInflater.from(this).inflate(R.layout.dialog_options, null);
                  dialog.setContentView(view);

                  Window w = dialog.getWindow();
                  if (w != null) {
                      w.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
                      int maxW = Math.min(Math.round(360 * getResources().getDisplayMetrics().density),
                              getResources().getDisplayMetrics().widthPixels - Math.round(48 * getResources().getDisplayMetrics().density));
                      w.setLayout(maxW, WindowManager.LayoutParams.WRAP_CONTENT);
                      w.setDimAmount(0.65f);
                  }

                  TextView tvDlgTitle = view.findViewById(R.id.tvDialogTitle);
                  LinearLayout container = view.findViewById(R.id.optionsContainer);
                  tvDlgTitle.setText(titleText);

                  View focusTarget = null;
                  LayoutInflater inf = LayoutInflater.from(this);
                  for (OptionItem item : items) {
                      View row = inf.inflate(R.layout.item_option, container, false);
                      TextView tvLabel = row.findViewById(R.id.tvOptionLabel);
                      TextView tvCheck = row.findViewById(R.id.tvOptionCheck);
                      tvLabel.setText(item.label);
                      tvCheck.setVisibility(item.selected ? View.VISIBLE : View.INVISIBLE);
                      row.setActivated(item.selected);
                      if (item.selected && focusTarget == null) focusTarget = row;

                      row.setOnClickListener(v -> {
                          dismissDialog();
                          item.action.run();
                      });
                      container.addView(row);
                  }

                  if (focusTarget == null && container.getChildCount() > 0) {
                      focusTarget = container.getChildAt(0);
                  }

                  dialog.setOnDismissListener(d -> {
                      if (activeDialog == dialog) activeDialog = null;
                      hideSystemBars();
                      showControls(false);
                  });

                  activeDialog = dialog;
                  dialog.show();
                  if (focusTarget != null) focusTarget.post(focusTarget::requestFocus);
              }

              private void dismissDialog() {
                  if (activeDialog != null) {
                      try { if (activeDialog.isShowing()) activeDialog.dismiss(); } catch (Exception ignored) {}
                      activeDialog = null;
                  }
              }

              private String formatTime(long ms) {
                  long totalSec = Math.max(0L, ms / 1000L);
                  long h = totalSec / 3600L;
                  long m = (totalSec % 3600L) / 60L;
                  long s = totalSec % 60L;
                  if (h > 0) {
                      return String.format(Locale.ROOT, "%d:%02d:%02d", h, m, s);
                  }
                  return String.format(Locale.ROOT, "%02d:%02d", m, s);
              }

              @Override
              public boolean dispatchKeyEvent(KeyEvent event) {
                  if (event.getAction() == KeyEvent.ACTION_DOWN && activeDialog == null) {
                      int code = event.getKeyCode();
                      boolean visible = controlsOverlay.getVisibility() == View.VISIBLE;

                      if (code == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE) {
                          togglePlayPause();
                          showControls(false);
                          return true;
                      }

                      if (!visible) {
                          if (code == KeyEvent.KEYCODE_DPAD_LEFT || code == KeyEvent.KEYCODE_MEDIA_REWIND) {
                              seekBy(-SEEK_STEP_MS);
                              showControls(false);
                              return true;
                          } else if (code == KeyEvent.KEYCODE_DPAD_RIGHT || code == KeyEvent.KEYCODE_MEDIA_FAST_FORWARD) {
                              seekBy(SEEK_STEP_MS);
                              showControls(false);
                              return true;
                          } else if (code == KeyEvent.KEYCODE_DPAD_CENTER || code == KeyEvent.KEYCODE_ENTER
                                  || code == KeyEvent.KEYCODE_DPAD_UP || code == KeyEvent.KEYCODE_DPAD_DOWN) {
                              showControls(true);
                              return true;
                          }
                      } else {
                          if (code == KeyEvent.KEYCODE_BACK) {
                              hideControls();
                              return true;
                          }
                          handler.removeCallbacks(hideControlsTask);
                          handler.postDelayed(hideControlsTask, 7_000L);
                      }
                  }
                  return super.dispatchKeyEvent(event);
              }

              private void releasePlayer() {
                  if (playerView != null) playerView.setPlayer(null);
                  if (player != null) {
                      try { player.release(); } catch (Exception ignored) {}
                      player = null;
                  }
              }

              @Override
              protected void onStart() {
                  super.onStart();
                  initAndPlay();
              }

              @Override
              protected void onStop() {
                  super.onStop();
                  dismissDialog();
                  savePosition(false);
                  handler.removeCallbacksAndMessages(null);
                  releasePlayer();
              }

              @Override
              protected void onResume() {
                  super.onResume();
                  hideSystemBars();
              }
          }
          EOF


      - name: Create VOD XML files and patch app
        run: |
          mkdir -p app/src/main/res/drawable
          mkdir -p app/src/main/res/layout

          cat << 'EOF' > app/src/main/res/drawable/bg_vod_card.xml
          <?xml version="1.0" encoding="utf-8"?>
          <selector xmlns:android="http://schemas.android.com/apk/res/android">
              <item android:state_focused="true">
                  <shape android:shape="rectangle">
                      <solid android:color="#182235" />
                      <stroke android:width="2dp" android:color="#00E5FF" />
                      <corners android:radius="10dp" />
                  </shape>
              </item>
              <item android:state_pressed="true">
                  <shape android:shape="rectangle">
                      <solid android:color="#243047" />
                      <stroke android:width="1.5dp" android:color="#FFFFFF" />
                      <corners android:radius="10dp" />
                  </shape>
              </item>
              <item>
                  <shape android:shape="rectangle">
                      <solid android:color="#CC0C121E" />
                      <stroke android:width="1dp" android:color="#26FFFFFF" />
                      <corners android:radius="10dp" />
                  </shape>
              </item>
          </selector>
          EOF

          cat << 'EOF' > app/src/main/res/drawable/bg_vod_tab.xml
          <?xml version="1.0" encoding="utf-8"?>
          <selector xmlns:android="http://schemas.android.com/apk/res/android">
              <item android:state_focused="true">
                  <shape android:shape="rectangle">
                      <solid android:color="#3D00B4D8" />
                      <stroke android:width="1.5dp" android:color="#00E5FF" />
                      <corners android:radius="8dp" />
                  </shape>
              </item>
              <item android:state_activated="true">
                  <shape android:shape="rectangle">
                      <solid android:color="#26EF233C" />
                      <stroke android:width="1.5dp" android:color="#EF233C" />
                      <corners android:radius="8dp" />
                  </shape>
              </item>
              <item>
                  <shape android:shape="rectangle">
                      <solid android:color="#14FFFFFF" />
                      <stroke android:width="1dp" android:color="#22FFFFFF" />
                      <corners android:radius="8dp" />
                  </shape>
              </item>
          </selector>
          EOF

          cat << 'EOF' > app/src/main/res/drawable/bg_episode_item.xml
          <?xml version="1.0" encoding="utf-8"?>
          <selector xmlns:android="http://schemas.android.com/apk/res/android">
              <item android:state_focused="true">
                  <shape android:shape="rectangle">
                      <solid android:color="#3D00B4D8" />
                      <stroke android:width="2dp" android:color="#00E5FF" />
                      <corners android:radius="8dp" />
                  </shape>
              </item>
              <item android:state_activated="true">
                  <shape android:shape="rectangle">
                      <solid android:color="#2622C55E" />
                      <stroke android:width="1.5dp" android:color="#22C55E" />
                      <corners android:radius="8dp" />
                  </shape>
              </item>
              <item>
                  <shape android:shape="rectangle">
                      <solid android:color="#14FFFFFF" />
                      <stroke android:width="1dp" android:color="#22FFFFFF" />
                      <corners android:radius="8dp" />
                  </shape>
              </item>
          </selector>
          EOF

          cat << 'EOF' > app/src/main/res/drawable/bg_vod_ctrl_btn.xml
          <?xml version="1.0" encoding="utf-8"?>
          <selector xmlns:android="http://schemas.android.com/apk/res/android">
              <item android:state_focused="true">
                  <shape android:shape="rectangle">
                      <solid android:color="#3D00B4D8" />
                      <stroke android:width="1.5dp" android:color="#00E5FF" />
                      <corners android:radius="8dp" />
                  </shape>
              </item>
              <item android:state_pressed="true">
                  <shape android:shape="rectangle">
                      <solid android:color="#33FFFFFF" />
                      <corners android:radius="8dp" />
                  </shape>
              </item>
              <item>
                  <shape android:shape="rectangle">
                      <solid android:color="#24FFFFFF" />
                      <stroke android:width="1dp" android:color="#33FFFFFF" />
                      <corners android:radius="8dp" />
                  </shape>
              </item>
          </selector>
          EOF

          cat << 'EOF' > app/src/main/res/drawable/ic_qb_movies.xml
          <?xml version="1.0" encoding="utf-8"?>
          <vector xmlns:android="http://schemas.android.com/apk/res/android"
              android:width="24dp"
              android:height="24dp"
              android:viewportWidth="24"
              android:viewportHeight="24">
              <path
                  android:fillColor="#FFFFFF"
                  android:pathData="M18,4l2,4h-3l-2,-4h-2l2,4h-3l-2,-4H8l2,4H7L5,4H4c-1.1,0 -1.99,0.9 -1.99,2L2,18c0,1.1 0.9,2 2,2h16c1.1,0 2,-0.9 2,-2V4h-4z" />
          </vector>
          EOF

          cat << 'EOF' > app/src/main/res/drawable/ic_qb_series.xml
          <?xml version="1.0" encoding="utf-8"?>
          <vector xmlns:android="http://schemas.android.com/apk/res/android"
              android:width="24dp"
              android:height="24dp"
              android:viewportWidth="24"
              android:viewportHeight="24">
              <path
                  android:fillColor="#FFFFFF"
                  android:pathData="M21,3H3c-1.1,0 -2,0.9 -2,2v12c0,1.1 0.9,2 2,2h5v2h8v-2h5c1.1,0 1.99,-0.9 1.99,-2L23,5c0,-1.1 -0.9,-2 -2,-2zM21,17H3V5h18v12z" />
          </vector>
          EOF

          cat << 'EOF' > app/src/main/res/layout/item_vod_card.xml
          <?xml version="1.0" encoding="utf-8"?>
          <LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
              android:layout_width="match_parent"
              android:layout_height="wrap_content"
              android:layout_margin="6dp"
              android:background="@drawable/bg_vod_card"
              android:clickable="true"
              android:focusable="true"
              android:orientation="vertical"
              android:padding="4dp">

              <FrameLayout
                  android:layout_width="match_parent"
                  android:layout_height="175dp">

                  <ImageView
                      android:id="@+id/ivVodPoster"
                      android:layout_width="match_parent"
                      android:layout_height="match_parent"
                      android:background="#0F172A"
                      android:contentDescription="poster"
                      android:scaleType="centerCrop" />

                  <TextView
                      android:id="@+id/tvVodBadge"
                      android:layout_width="wrap_content"
                      android:layout_height="wrap_content"
                      android:layout_gravity="top|end"
                      android:layout_margin="6dp"
                      android:background="#CC05080F"
                      android:paddingStart="6dp"
                      android:paddingTop="2dp"
                      android:paddingEnd="6dp"
                      android:paddingBottom="2dp"
                      android:textColor="#FBBF24"
                      android:textSize="10sp"
                      android:textStyle="bold"
                      android:visibility="gone" />
              </FrameLayout>

              <TextView
                  android:id="@+id/tvVodTitle"
                  android:layout_width="match_parent"
                  android:layout_height="wrap_content"
                  android:layout_marginStart="4dp"
                  android:layout_marginTop="6dp"
                  android:layout_marginEnd="4dp"
                  android:ellipsize="end"
                  android:maxLines="1"
                  android:textColor="#F8FAFC"
                  android:textSize="12sp"
                  android:textStyle="bold" />

              <TextView
                  android:id="@+id/tvVodMeta"
                  android:layout_width="match_parent"
                  android:layout_height="wrap_content"
                  android:layout_marginStart="4dp"
                  android:layout_marginEnd="4dp"
                  android:layout_marginBottom="4dp"
                  android:ellipsize="end"
                  android:maxLines="1"
                  android:textColor="#94A3B8"
                  android:textSize="10sp" />
          </LinearLayout>
          EOF

          cat << 'EOF' > app/src/main/res/layout/item_episode.xml
          <?xml version="1.0" encoding="utf-8"?>
          <LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
              android:layout_width="match_parent"
              android:layout_height="44dp"
              android:layout_margin="4dp"
              android:background="@drawable/bg_episode_item"
              android:clickable="true"
              android:focusable="true"
              android:gravity="center"
              android:orientation="vertical"
              android:paddingStart="6dp"
              android:paddingEnd="6dp">

              <TextView
                  android:id="@+id/tvEpTitle"
                  android:layout_width="wrap_content"
                  android:layout_height="wrap_content"
                  android:ellipsize="end"
                  android:maxLines="1"
                  android:textColor="#F8FAFC"
                  android:textSize="12sp"
                  android:textStyle="bold" />
          </LinearLayout>
          EOF

          cat << 'EOF' > app/src/main/res/layout/dialog_series_episodes.xml
          <?xml version="1.0" encoding="utf-8"?>
          <LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
              android:layout_width="match_parent"
              android:layout_height="match_parent"
              android:background="@drawable/bg_dialog"
              android:layoutDirection="ltr"
              android:orientation="vertical"
              android:padding="16dp">

              <LinearLayout
                  android:layout_width="match_parent"
                  android:layout_height="wrap_content"
                  android:gravity="center_vertical"
                  android:orientation="horizontal"
                  android:paddingBottom="10dp">

                  <ImageView
                      android:id="@+id/ivSeriesDialogPoster"
                      android:layout_width="64dp"
                      android:layout_height="92dp"
                      android:background="#0F172A"
                      android:contentDescription="poster"
                      android:scaleType="centerCrop" />

                  <LinearLayout
                      android:layout_width="0dp"
                      android:layout_height="wrap_content"
                      android:layout_marginStart="12dp"
                      android:layout_marginEnd="10dp"
                      android:layout_weight="1"
                      android:orientation="vertical">

                      <TextView
                          android:id="@+id/tvSeriesDialogTitle"
                          android:layout_width="match_parent"
                          android:layout_height="wrap_content"
                          android:ellipsize="end"
                          android:maxLines="2"
                          android:textColor="#FFFFFF"
                          android:textSize="18sp"
                          android:textStyle="bold" />

                      <TextView
                          android:id="@+id/tvSeriesDialogMeta"
                          android:layout_width="match_parent"
                          android:layout_height="wrap_content"
                          android:layout_marginTop="4dp"
                          android:textColor="#94A3B8"
                          android:textSize="12sp" />
                  </LinearLayout>

                  <Button
                      android:id="@+id/btnSeriesDialogClose"
                      android:layout_width="wrap_content"
                      android:layout_height="34dp"
                      android:background="@drawable/bg_info_btn"
                      android:focusable="true"
                      android:paddingStart="12dp"
                      android:paddingEnd="12dp"
                      android:text="گرتن"
                      android:textAllCaps="false"
                      android:textColor="#FFFFFF"
                      android:textSize="12sp"
                      android:textStyle="bold" />
              </LinearLayout>

              <HorizontalScrollView
                  android:layout_width="match_parent"
                  android:layout_height="wrap_content"
                  android:layout_marginBottom="10dp"
                  android:scrollbars="none">

                  <LinearLayout
                      android:id="@+id/llSeasons"
                      android:layout_width="wrap_content"
                      android:layout_height="wrap_content"
                      android:orientation="horizontal" />
              </HorizontalScrollView>

              <View
                  android:layout_width="match_parent"
                  android:layout_height="1dp"
                  android:layout_marginBottom="8dp"
                  android:background="#26FFFFFF" />

              <androidx.recyclerview.widget.RecyclerView
                  android:id="@+id/rvEpisodes"
                  android:layout_width="match_parent"
                  android:layout_height="0dp"
                  android:layout_weight="1"
                  android:clipToPadding="false"
                  android:padding="2dp" />
          </LinearLayout>
          EOF

          cat << 'EOF' > app/src/main/res/layout/activity_vod.xml
          <?xml version="1.0" encoding="utf-8"?>
          <LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
              android:id="@+id/vodRoot"
              android:layout_width="match_parent"
              android:layout_height="match_parent"
              android:background="#FF05080F"
              android:layoutDirection="ltr"
              android:orientation="vertical"
              android:padding="12dp">

              <!-- Top Header -->
              <LinearLayout
                  android:layout_width="match_parent"
                  android:layout_height="wrap_content"
                  android:layout_marginBottom="10dp"
                  android:gravity="center_vertical"
                  android:orientation="horizontal">

                  <Button
                      android:id="@+id/btnVodBack"
                      android:layout_width="wrap_content"
                      android:layout_height="36dp"
                      android:layout_marginEnd="10dp"
                      android:background="@drawable/bg_info_btn"
                      android:focusable="true"
                      android:minWidth="0dp"
                      android:paddingStart="12dp"
                      android:paddingEnd="12dp"
                      android:text="← TV"
                      android:textAllCaps="false"
                      android:textColor="#FFFFFF"
                      android:textSize="12sp"
                      android:textStyle="bold" />

                  <Button
                      android:id="@+id/btnTabMovies"
                      android:layout_width="wrap_content"
                      android:layout_height="36dp"
                      android:layout_marginEnd="8dp"
                      android:background="@drawable/bg_vod_tab"
                      android:focusable="true"
                      android:paddingStart="16dp"
                      android:paddingEnd="16dp"
                      android:text="فیلم"
                      android:textAllCaps="false"
                      android:textColor="#FFFFFF"
                      android:textSize="13sp"
                      android:textStyle="bold" />

                  <Button
                      android:id="@+id/btnTabSeries"
                      android:layout_width="wrap_content"
                      android:layout_height="36dp"
                      android:layout_marginEnd="12dp"
                      android:background="@drawable/bg_vod_tab"
                      android:focusable="true"
                      android:paddingStart="16dp"
                      android:paddingEnd="16dp"
                      android:text="زنجیرە"
                      android:textAllCaps="false"
                      android:textColor="#FFFFFF"
                      android:textSize="13sp"
                      android:textStyle="bold" />

                  <EditText
                      android:id="@+id/etVodSearch"
                      android:layout_width="0dp"
                      android:layout_height="36dp"
                      android:layout_marginEnd="8dp"
                      android:layout_weight="1"
                      android:background="@drawable/bg_input"
                      android:hint="لێگەڕین..."
                      android:imeOptions="actionSearch"
                      android:inputType="text"
                      android:paddingStart="12dp"
                      android:paddingEnd="12dp"
                      android:singleLine="true"
                      android:textColor="#FFFFFF"
                      android:textColorHint="#94A3B8"
                      android:textSize="12sp" />

                  <Button
                      android:id="@+id/btnVodRefresh"
                      android:layout_width="wrap_content"
                      android:layout_height="36dp"
                      android:background="@drawable/bg_info_btn"
                      android:focusable="true"
                      android:minWidth="0dp"
                      android:paddingStart="12dp"
                      android:paddingEnd="12dp"
                      android:text="↺ Refresh"
                      android:textAllCaps="false"
                      android:textColor="#00E5FF"
                      android:textSize="12sp"
                      android:textStyle="bold" />
              </LinearLayout>

              <!-- Category Chips -->
              <HorizontalScrollView
                  android:layout_width="match_parent"
                  android:layout_height="wrap_content"
                  android:layout_marginBottom="8dp"
                  android:scrollbars="none">

                  <LinearLayout
                      android:id="@+id/vodGroupsContainer"
                      android:layout_width="wrap_content"
                      android:layout_height="wrap_content"
                      android:orientation="horizontal" />
              </HorizontalScrollView>

              <!-- Grid + Empty/Progress -->
              <FrameLayout
                  android:layout_width="match_parent"
                  android:layout_height="0dp"
                  android:layout_weight="1">

                  <androidx.recyclerview.widget.RecyclerView
                      android:id="@+id/rvVodGrid"
                      android:layout_width="match_parent"
                      android:layout_height="match_parent"
                      android:clipToPadding="false"
                      android:padding="4dp" />

                  <TextView
                      android:id="@+id/tvVodEmpty"
                      android:layout_width="match_parent"
                      android:layout_height="wrap_content"
                      android:layout_gravity="center"
                      android:gravity="center"
                      android:padding="24dp"
                      android:textColor="#94A3B8"
                      android:textSize="14sp"
                      android:textStyle="bold"
                      android:visibility="gone" />

                  <ProgressBar
                      android:id="@+id/vodProgress"
                      android:layout_width="40dp"
                      android:layout_height="40dp"
                      android:layout_gravity="center"
                      android:indeterminateTint="#00E5FF"
                      android:visibility="gone" />
              </FrameLayout>
          </LinearLayout>
          EOF

          cat << 'EOF' > app/src/main/res/layout/activity_vod_player.xml
          <?xml version="1.0" encoding="utf-8"?>
          <FrameLayout xmlns:android="http://schemas.android.com/apk/res/android"
              xmlns:app="http://schemas.android.com/apk/res-auto"
              android:layout_width="match_parent"
              android:layout_height="match_parent"
              android:background="#000000"
              android:layoutDirection="ltr">

              <androidx.media3.ui.PlayerView
                  android:id="@+id/vodPlayerView"
                  android:layout_width="match_parent"
                  android:layout_height="match_parent"
                  app:surface_type="surface_view"
                  app:use_controller="false" />

              <ProgressBar
                  android:id="@+id/vodPlayerProgress"
                  android:layout_width="42dp"
                  android:layout_height="42dp"
                  android:layout_gravity="center"
                  android:indeterminateTint="#00E5FF"
                  android:visibility="gone" />

              <LinearLayout
                  android:id="@+id/vodControlsOverlay"
                  android:layout_width="match_parent"
                  android:layout_height="match_parent"
                  android:background="#66000000"
                  android:orientation="vertical"
                  android:padding="16dp"
                  android:visibility="gone">

                  <!-- Top Info Header -->
                  <LinearLayout
                      android:layout_width="match_parent"
                      android:layout_height="wrap_content"
                      android:background="@drawable/bg_quick_bar"
                      android:gravity="center_vertical"
                      android:orientation="horizontal"
                      android:paddingStart="12dp"
                      android:paddingTop="8dp"
                      android:paddingEnd="14dp"
                      android:paddingBottom="8dp">

                      <Button
                          android:id="@+id/btnVodBackPlayer"
                          android:layout_width="wrap_content"
                          android:layout_height="34dp"
                          android:layout_marginEnd="12dp"
                          android:background="@drawable/bg_vod_ctrl_btn"
                          android:focusable="true"
                          android:minWidth="0dp"
                          android:paddingStart="12dp"
                          android:paddingEnd="12dp"
                          android:text="← گەڕان"
                          android:textAllCaps="false"
                          android:textColor="#FFFFFF"
                          android:textSize="12sp"
                          android:textStyle="bold" />

                      <LinearLayout
                          android:layout_width="0dp"
                          android:layout_height="wrap_content"
                          android:layout_weight="1"
                          android:orientation="vertical">

                          <TextView
                              android:id="@+id/tvVodPlayerTitle"
                              android:layout_width="match_parent"
                              android:layout_height="wrap_content"
                              android:ellipsize="end"
                              android:maxLines="1"
                              android:textColor="#FFFFFF"
                              android:textSize="16sp"
                              android:textStyle="bold" />

                          <TextView
                              android:id="@+id/tvVodPlayerSub"
                              android:layout_width="match_parent"
                              android:layout_height="wrap_content"
                              android:ellipsize="end"
                              android:maxLines="1"
                              android:textColor="#00E5FF"
                              android:textSize="12sp" />
                      </LinearLayout>
                  </LinearLayout>

                  <!-- Middle Spacer -->
                  <View
                      android:layout_width="match_parent"
                      android:layout_height="0dp"
                      android:layout_weight="1"
                      android:clickable="false" />

                  <!-- Bottom Player Controls Card -->
                  <LinearLayout
                      android:layout_width="match_parent"
                      android:layout_height="wrap_content"
                      android:background="@drawable/bg_quick_bar"
                      android:orientation="vertical"
                      android:paddingStart="14dp"
                      android:paddingTop="10dp"
                      android:paddingEnd="14dp"
                      android:paddingBottom="12dp">

                      <!-- Seek Row -->
                      <LinearLayout
                          android:layout_width="match_parent"
                          android:layout_height="wrap_content"
                          android:layout_marginBottom="8dp"
                          android:gravity="center_vertical"
                          android:orientation="horizontal">

                          <TextView
                              android:id="@+id/tvVodCurTime"
                              android:layout_width="wrap_content"
                              android:layout_height="wrap_content"
                              android:minWidth="46dp"
                              android:text="00:00"
                              android:textColor="#E2E8F0"
                              android:textSize="12sp"
                              android:textStyle="bold" />

                          <SeekBar
                              android:id="@+id/vodSeekBar"
                              android:layout_width="0dp"
                              android:layout_height="wrap_content"
                              android:layout_marginStart="8dp"
                              android:layout_marginEnd="8dp"
                              android:layout_weight="1"
                              android:focusable="true"
                              android:progressBackgroundTint="#44FFFFFF"
                              android:progressTint="#00E5FF"
                              android:thumbTint="#00E5FF" />

                          <TextView
                              android:id="@+id/tvVodTotalTime"
                              android:layout_width="wrap_content"
                              android:layout_height="wrap_content"
                              android:gravity="end"
                              android:minWidth="46dp"
                              android:text="00:00"
                              android:textColor="#94A3B8"
                              android:textSize="12sp"
                              android:textStyle="bold" />
                      </LinearLayout>

                      <!-- Buttons Row -->
                      <HorizontalScrollView
                          android:layout_width="match_parent"
                          android:layout_height="wrap_content"
                          android:fillViewport="true"
                          android:scrollbars="none">

                          <LinearLayout
                              android:layout_width="wrap_content"
                              android:layout_height="wrap_content"
                              android:gravity="center_vertical"
                              android:orientation="horizontal">

                              <Button
                                  android:id="@+id/btnVodPrevEp"
                                  android:layout_width="wrap_content"
                                  android:layout_height="36dp"
                                  android:layout_marginEnd="6dp"
                                  android:background="@drawable/bg_vod_ctrl_btn"
                                  android:focusable="true"
                                  android:minWidth="0dp"
                                  android:paddingStart="10dp"
                                  android:paddingEnd="10dp"
                                  android:text="⏮ بەرێ"
                                  android:textAllCaps="false"
                                  android:textColor="#FFFFFF"
                                  android:textSize="12sp"
                                  android:textStyle="bold"
                                  android:visibility="gone" />

                              <Button
                                  android:id="@+id/btnVodRew"
                                  android:layout_width="wrap_content"
                                  android:layout_height="36dp"
                                  android:layout_marginEnd="6dp"
                                  android:background="@drawable/bg_vod_ctrl_btn"
                                  android:focusable="true"
                                  android:minWidth="0dp"
                                  android:paddingStart="12dp"
                                  android:paddingEnd="12dp"
                                  android:text="⏪ -10s"
                                  android:textAllCaps="false"
                                  android:textColor="#FFFFFF"
                                  android:textSize="12sp"
                                  android:textStyle="bold" />

                              <Button
                                  android:id="@+id/btnVodPlayPause"
                                  android:layout_width="wrap_content"
                                  android:layout_height="38dp"
                                  android:layout_marginEnd="6dp"
                                  android:background="@drawable/bg_fit_btn"
                                  android:focusable="true"
                                  android:minWidth="0dp"
                                  android:paddingStart="16dp"
                                  android:paddingEnd="16dp"
                                  android:text="❚❚ راوەستان"
                                  android:textAllCaps="false"
                                  android:textColor="#FFFFFF"
                                  android:textSize="12sp"
                                  android:textStyle="bold" />

                              <Button
                                  android:id="@+id/btnVodFwd"
                                  android:layout_width="wrap_content"
                                  android:layout_height="36dp"
                                  android:layout_marginEnd="6dp"
                                  android:background="@drawable/bg_vod_ctrl_btn"
                                  android:focusable="true"
                                  android:minWidth="0dp"
                                  android:paddingStart="12dp"
                                  android:paddingEnd="12dp"
                                  android:text="+10s ⏩"
                                  android:textAllCaps="false"
                                  android:textColor="#FFFFFF"
                                  android:textSize="12sp"
                                  android:textStyle="bold" />

                              <Button
                                  android:id="@+id/btnVodNextEp"
                                  android:layout_width="wrap_content"
                                  android:layout_height="36dp"
                                  android:layout_marginEnd="14dp"
                                  android:background="@drawable/bg_vod_ctrl_btn"
                                  android:focusable="true"
                                  android:minWidth="0dp"
                                  android:paddingStart="10dp"
                                  android:paddingEnd="10dp"
                                  android:text="پاشی ⏭"
                                  android:textAllCaps="false"
                                  android:textColor="#FFFFFF"
                                  android:textSize="12sp"
                                  android:textStyle="bold"
                                  android:visibility="gone" />

                              <Button
                                  android:id="@+id/btnVodSub"
                                  android:layout_width="wrap_content"
                                  android:layout_height="36dp"
                                  android:layout_marginEnd="6dp"
                                  android:background="@drawable/bg_vod_ctrl_btn"
                                  android:focusable="true"
                                  android:minWidth="0dp"
                                  android:paddingStart="12dp"
                                  android:paddingEnd="12dp"
                                  android:text="CC ژێرنڤیس"
                                  android:textAllCaps="false"
                                  android:textColor="#FFFFFF"
                                  android:textSize="12sp"
                                  android:textStyle="bold" />

                              <Button
                                  android:id="@+id/btnVodAudio"
                                  android:layout_width="wrap_content"
                                  android:layout_height="36dp"
                                  android:layout_marginEnd="6dp"
                                  android:background="@drawable/bg_vod_ctrl_btn"
                                  android:focusable="true"
                                  android:minWidth="0dp"
                                  android:paddingStart="12dp"
                                  android:paddingEnd="12dp"
                                  android:text="♪ دەنگ"
                                  android:textAllCaps="false"
                                  android:textColor="#FFFFFF"
                                  android:textSize="12sp"
                                  android:textStyle="bold" />

                              <Button
                                  android:id="@+id/btnVodQuality"
                                  android:layout_width="wrap_content"
                                  android:layout_height="36dp"
                                  android:layout_marginEnd="6dp"
                                  android:background="@drawable/bg_vod_ctrl_btn"
                                  android:focusable="true"
                                  android:minWidth="0dp"
                                  android:paddingStart="12dp"
                                  android:paddingEnd="12dp"
                                  android:text="کوالیتی"
                                  android:textAllCaps="false"
                                  android:textColor="#FFFFFF"
                                  android:textSize="12sp"
                                  android:textStyle="bold" />

                              <Button
                                  android:id="@+id/btnVodFit"
                                  android:layout_width="wrap_content"
                                  android:layout_height="36dp"
                                  android:background="@drawable/bg_vod_ctrl_btn"
                                  android:focusable="true"
                                  android:minWidth="0dp"
                                  android:paddingStart="12dp"
                                  android:paddingEnd="12dp"
                                  android:text="FIT"
                                  android:textAllCaps="false"
                                  android:textColor="#00E5FF"
                                  android:textSize="12sp"
                                  android:textStyle="bold" />
                          </LinearLayout>
                      </HorizontalScrollView>
                  </LinearLayout>
              </LinearLayout>
          </FrameLayout>
          EOF

          python3 - << 'PY'
          import re, sys

          def read_file(path):
              with open(path, "r", encoding="utf-8") as f:
                  return f.read()

          def write_file(path, data):
              with open(path, "w", encoding="utf-8") as f:
                  f.write(data)

          # 1) Patch AndroidManifest.xml
          manifest_path = "app/src/main/AndroidManifest.xml"
          manifest = read_file(manifest_path)

          if "usesCleartextTraffic" not in manifest:
              manifest, count = re.subn(
                  r'<application(?=\s|>)',
                  '<application\n        android:usesCleartextTraffic="true"',
                  manifest,
                  count=1,
              )
              if count == 0:
                  sys.exit("ERROR: <application> tag not found in AndroidManifest.xml")

          if ".VodActivity" not in manifest:
              if "</application>" not in manifest:
                  sys.exit("ERROR: </application> not found in AndroidManifest.xml")
              vod_activities = '''        <activity
                      android:name=".VodActivity"
                      android:configChanges="orientation|screenSize|screenLayout|keyboardHidden|keyboard"
                      android:exported="false"
                      android:screenOrientation="sensorLandscape"
                      android:theme="@style/Theme.STvPlus" />

                  <activity
                      android:name=".VodPlayerActivity"
                      android:configChanges="orientation|screenSize|screenLayout|keyboardHidden|keyboard"
                      android:exported="false"
                      android:screenOrientation="sensorLandscape"
                      android:theme="@style/Theme.STvPlus" />

              </application>'''
              manifest = manifest.replace("</application>", vod_activities, 1)
              write_file(manifest_path, manifest)
              print("OK: AndroidManifest.xml patched")
          else:
              write_file(manifest_path, manifest)
              print("SKIP: AndroidManifest.xml already contains VodActivity")

          # 2) Patch activity_main.xml (Quick Bar + Channels Drawer VOD buttons)
          layout_path = "app/src/main/res/layout/activity_main.xml"
          layout = read_file(layout_path)

          if "btnQbMovies" not in layout:
              idx_ch = layout.find('android:id="@+id/btnQbChannels"')
              if idx_ch == -1:
                  sys.exit("ERROR: btnQbChannels not found in activity_main.xml")

              old_nr = 'android:nextFocusRight="@+id/btnQbHistory"'
              idx_nr = layout.find(old_nr, idx_ch)
              if idx_nr == -1:
                  sys.exit("ERROR: nextFocusRight=btnQbHistory not found after btnQbChannels")
              layout = layout[:idx_nr] + 'android:nextFocusRight="@+id/btnQbMovies"' + layout[idx_nr + len(old_nr):]

              idx_hist = layout.find('android:id="@+id/btnQbHistory"')
              if idx_hist == -1:
                  sys.exit("ERROR: btnQbHistory not found in activity_main.xml")

              old_nl = 'android:nextFocusLeft="@+id/btnQbChannels"'
              idx_nl = layout.find(old_nl, idx_hist)
              if idx_nl == -1:
                  sys.exit("ERROR: nextFocusLeft=btnQbChannels not found after btnQbHistory")
              layout = layout[:idx_nl] + 'android:nextFocusLeft="@+id/btnQbSeries"' + layout[idx_nl + len(old_nl):]

              hist_start = layout.rfind("<LinearLayout", 0, idx_hist)
              if hist_start == -1:
                  sys.exit("ERROR: opening <LinearLayout for btnQbHistory not found")

              qb_vod = '''<LinearLayout
                      android:id="@+id/btnQbMovies"
                      android:layout_width="96dp"
                      android:layout_height="64dp"
                      android:layout_marginEnd="8dp"
                      android:background="@drawable/bg_qb_btn"
                      android:clickable="true"
                      android:focusable="true"
                      android:gravity="center"
                      android:nextFocusDown="@+id/btnQbMovies"
                      android:nextFocusLeft="@+id/btnQbChannels"
                      android:nextFocusRight="@+id/btnQbSeries"
                      android:nextFocusUp="@+id/btnQbMovies"
                      android:orientation="vertical"
                      android:padding="6dp">

                      <ImageView
                          android:layout_width="22dp"
                          android:layout_height="22dp"
                          android:contentDescription="movies"
                          android:src="@drawable/ic_qb_movies" />

                      <TextView
                          android:layout_width="wrap_content"
                          android:layout_height="wrap_content"
                          android:layout_marginTop="4dp"
                          android:maxLines="1"
                          android:text="فیلم"
                          android:textColor="#F8FAFC"
                          android:textSize="11sp"
                          android:textStyle="bold" />
                  </LinearLayout>

                  <LinearLayout
                      android:id="@+id/btnQbSeries"
                      android:layout_width="96dp"
                      android:layout_height="64dp"
                      android:layout_marginEnd="8dp"
                      android:background="@drawable/bg_qb_btn"
                      android:clickable="true"
                      android:focusable="true"
                      android:gravity="center"
                      android:nextFocusDown="@+id/btnQbSeries"
                      android:nextFocusLeft="@+id/btnQbMovies"
                      android:nextFocusRight="@+id/btnQbHistory"
                      android:nextFocusUp="@+id/btnQbSeries"
                      android:orientation="vertical"
                      android:padding="6dp">

                      <ImageView
                          android:layout_width="22dp"
                          android:layout_height="22dp"
                          android:contentDescription="series"
                          android:src="@drawable/ic_qb_series" />

                      <TextView
                          android:layout_width="wrap_content"
                          android:layout_height="wrap_content"
                          android:layout_marginTop="4dp"
                          android:maxLines="1"
                          android:text="زنجیرە"
                          android:textColor="#F8FAFC"
                          android:textSize="11sp"
                          android:textStyle="bold" />
                  </LinearLayout>

                  '''
              layout = layout[:hist_start] + qb_vod + layout[hist_start:]

          if "btnDrawerMovies" not in layout:
              idx_banner = layout.find('android:id="@+id/mvPickBanner"')
              if idx_banner == -1:
                  sys.exit("ERROR: mvPickBanner not found in activity_main.xml")
              banner_start = layout.rfind("<TextView", 0, idx_banner)
              if banner_start == -1:
                  sys.exit("ERROR: opening <TextView for mvPickBanner not found")

              drawer_vod = '''<LinearLayout
                      android:layout_width="match_parent"
                      android:layout_height="wrap_content"
                      android:orientation="horizontal"
                      android:paddingStart="12dp"
                      android:paddingEnd="12dp"
                      android:paddingBottom="8dp">

                      <Button
                          android:id="@+id/btnDrawerMovies"
                          android:layout_width="0dp"
                          android:layout_height="34dp"
                          android:layout_marginEnd="6dp"
                          android:layout_weight="1"
                          android:background="@drawable/bg_vod_tab"
                          android:focusable="true"
                          android:text="فیلم"
                          android:textAllCaps="false"
                          android:textColor="#FFFFFF"
                          android:textSize="12sp"
                          android:textStyle="bold" />

                      <Button
                          android:id="@+id/btnDrawerSeries"
                          android:layout_width="0dp"
                          android:layout_height="34dp"
                          android:layout_weight="1"
                          android:background="@drawable/bg_vod_tab"
                          android:focusable="true"
                          android:text="زنجیرە"
                          android:textAllCaps="false"
                          android:textColor="#FFFFFF"
                          android:textSize="12sp"
                          android:textStyle="bold" />
                  </LinearLayout>

                  '''
              layout = layout[:banner_start] + drawer_vod + layout[banner_start:]

          write_file(layout_path, layout)
          print("OK: activity_main.xml patched")

          # 3) Patch MainActivity.java
          java_path = "app/src/main/java/com/stvplus/player/MainActivity.java"
          java = read_file(java_path)

          if "import android.content.Intent;" not in java:
              target = "import android.content.Context;"
              if target not in java:
                  sys.exit("ERROR: import android.content.Context not found in MainActivity.java")
              java = java.replace(target, target + "\nimport android.content.Intent;", 1)

          if "btnQbMovies" not in java:
              old_fields = "private View btnQbChannels, btnQbHistory, btnQbSearch, btnQbMultiview, btnQbPip, btnQbSleep, btnQbAudio;"
              if old_fields not in java:
                  sys.exit("ERROR: btnQbChannels field line not found in MainActivity.java")
              java = java.replace(
                  old_fields,
                  "private View btnQbChannels, btnQbMovies, btnQbSeries, btnQbHistory, btnQbSearch, btnQbMultiview, btnQbPip, btnQbSleep, btnQbAudio;\n    private View btnDrawerMovies, btnDrawerSeries;",
                  1,
              )

              old_bind = "btnQbChannels = findViewById(R.id.btnQbChannels);"
              if old_bind not in java:
                  sys.exit("ERROR: btnQbChannels bind line not found in MainActivity.java")
              java = java.replace(
                  old_bind,
                  "btnQbChannels = findViewById(R.id.btnQbChannels);\n        btnQbMovies = findViewById(R.id.btnQbMovies);\n        btnQbSeries = findViewById(R.id.btnQbSeries);\n        btnDrawerMovies = findViewById(R.id.btnDrawerMovies);\n        btnDrawerSeries = findViewById(R.id.btnDrawerSeries);",
                  1,
              )

              pat = r'btnQbChannels\.setOnClickListener\(v\s*->\s*\{\s*setQuickBarVisible\(false,\s*false\);\s*setMenuVisible\(true,\s*false\);\s*\}\);'
              extra_listeners = '''btnQbChannels.setOnClickListener(v -> {
                      setQuickBarVisible(false, false);
                      setMenuVisible(true, false);
                  });

                  View.OnClickListener openMovies = v -> openVod(false);
                  View.OnClickListener openSeries = v -> openVod(true);
                  if (btnQbMovies != null) btnQbMovies.setOnClickListener(openMovies);
                  if (btnQbSeries != null) btnQbSeries.setOnClickListener(openSeries);
                  if (btnDrawerMovies != null) btnDrawerMovies.setOnClickListener(openMovies);
                  if (btnDrawerSeries != null) btnDrawerSeries.setOnClickListener(openSeries);'''
              java, n = re.subn(pat, extra_listeners, java, count=1)
              if n == 0:
                  sys.exit("ERROR: btnQbChannels listener not found in MainActivity.java")

          if "private void openVod(" not in java:
              anchor = "private void setQuickBarVisible("
              if anchor not in java:
                  sys.exit("ERROR: setQuickBarVisible not found in MainActivity.java")
              open_vod_method = '''private void openVod(boolean openSeries) {
                  if (movingChannelId != -1) finishMoveMode(false);
                  if (mvManager != null && mvManager.isActive()) {
                      mvManager.exit();
                      multiViewOverlay.setVisibility(View.GONE);
                      playerView.setVisibility(View.VISIBLE);
                  }
                  mvPickMode = MV_PICK_NONE;
                  mvPickBanner.setVisibility(View.GONE);
                  hideKeyboard();
                  uiHandler.removeCallbacks(hideInfoBarTask);
                  uiHandler.removeCallbacks(hideQuickBarTask);
                  uiHandler.removeCallbacks(hideMenuTask);
                  infoBar.setVisibility(View.GONE);
                  quickBarOverlay.setVisibility(View.GONE);
                  historyStrip.setVisibility(View.GONE);
                  menuOverlay.setVisibility(View.GONE);
                  colGroups.setVisibility(View.GONE);
                  channelAdapter.closeActions();
                  Intent intent = new Intent(this, VodActivity.class);
                  intent.putExtra("open_series", openSeries);
                  startActivity(intent);
              }

              '''
              java = java.replace(anchor, open_vod_method + anchor, 1)

          write_file(java_path, java)
          print("OK: MainActivity.java patched")
          PY
