package com.stvplus.player;

import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.TextView;
import android.widget.Toast;
import androidx.appcompat.app.AppCompatActivity;
import androidx.media3.ui.PlayerView;
import androidx.recyclerview.widget.LinearLayoutManager;
import androidx.recyclerview.widget.RecyclerView;
import com.bumptech.glide.Glide;
import com.stvplus.player.data.ChannelRepository;
import com.stvplus.player.data.StorageManager;
import com.stvplus.player.model.Channel;
import com.stvplus.player.player.PlayerController;
import com.stvplus.player.ui.ChannelAdapter;
import com.stvplus.player.ui.GroupAdapter;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public class MainActivity extends AppCompatActivity {
    private static final String GRP_ALL = "هەمی";
    private static final String GRP_FAV = "دڵخواز";

    private StorageManager storage;
    private ChannelRepository repository;
    private PlayerController playerController;

    private View loaderBox, errorScreen, infoBar, menuOverlay, colGroups;
    private TextView tvLoader, tvIbName, tvIbRes, tvIbCodec;
    private ImageView ivIbLogo;
    private Button btnFit, btnSrcFirebase, btnSrcJson, btnToggleGroups;
    private EditText etSearch;
    private RecyclerView rvGroups, rvChannels;

    private GroupAdapter groupAdapter;
    private ChannelAdapter channelAdapter;

    private final List<Channel> allChannels = new ArrayList<>();
    private final List<Channel> filteredChannels = new ArrayList<>();
    private String selectedGroup = GRP_ALL;
    private Channel currentChannel = null;
    private int currentPlayIndex = -1;

    private final Handler uiHandler = new Handler(Looper.getMainLooper());
    private final Runnable hideInfoBarTask = () -> infoBar.setVisibility(View.GONE);
    private final Runnable hideMenuTask = () -> setMenuVisible(false, false);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        setContentView(R.layout.activity_main);

        storage = new StorageManager(this);
        repository = new ChannelRepository(this);
        selectedGroup = storage.getLastGroupName();

        bindViews();
        setupPlayer();
        setupAdapters();
        setupListeners();
        loadSource(storage.getSelectedSource());
    }

    private void bindViews() {
        loaderBox = findViewById(R.id.loaderBox);
        tvLoader = findViewById(R.id.tvLoader);
        errorScreen = findViewById(R.id.errorScreen);
        infoBar = findViewById(R.id.infoBar);
        menuOverlay = findViewById(R.id.menuOverlay);
        colGroups = findViewById(R.id.colGroups);
        tvIbName = findViewById(R.id.tvIbName);
        tvIbRes = findViewById(R.id.tvIbRes);
        tvIbCodec = findViewById(R.id.tvIbCodec);
        ivIbLogo = findViewById(R.id.ivIbLogo);
        btnFit = findViewById(R.id.btnFit);
        btnSrcFirebase = findViewById(R.id.btnSrcFirebase);
        btnSrcJson = findViewById(R.id.btnSrcJson);
        btnToggleGroups = findViewById(R.id.btnToggleGroups);
        etSearch = findViewById(R.id.etSearch);
        rvGroups = findViewById(R.id.rvGroups);
        rvChannels = findViewById(R.id.rvChannels);
    }

    private void setupPlayer() {
        PlayerView playerView = findViewById(R.id.playerView);
        playerView.setOnClickListener(v ->
                setMenuVisible(menuOverlay.getVisibility() != View.VISIBLE, false));

        playerController = new PlayerController(this, playerView, new PlayerController.Callback() {
            @Override
            public void onBuffering() {
                errorScreen.setVisibility(View.GONE);
                loaderBox.setVisibility(View.VISIBLE);
            }

            @Override
            public void onReady() {
                loaderBox.setVisibility(View.GONE);
                errorScreen.setVisibility(View.GONE);
            }

            @Override
            public void onError(String reason) {
                loaderBox.setVisibility(View.GONE);
                errorScreen.setVisibility(View.VISIBLE);
                Toast.makeText(MainActivity.this, "کەناڵ کار ناکەت: " + reason, Toast.LENGTH_SHORT).show();
            }

            @Override
            public void onVideoSize(int width, int height) {
                tvIbRes.setText(width + " × " + height);
            }

            @Override
            public void onCodecInfo(String codecSummary) {
                tvIbCodec.setText(codecSummary);
            }
        });
    }

    private void setupAdapters() {
        rvGroups.setLayoutManager(new LinearLayoutManager(this));
        rvGroups.setHasFixedSize(true);
        groupAdapter = new GroupAdapter((item, pos) -> {
            selectedGroup = item.name;
            storage.setLastGroupName(selectedGroup);
            btnToggleGroups.setText(selectedGroup);
            applyFilter();
            colGroups.setVisibility(View.GONE);
            focusChannelAt(0);
            resetMenuTimer();
        });
        rvGroups.setAdapter(groupAdapter);

        rvChannels.setLayoutManager(new LinearLayoutManager(this));
        rvChannels.setHasFixedSize(true);
        channelAdapter = new ChannelAdapter(new ChannelAdapter.OnChannelAction() {
            @Override
            public void onPlay(Channel channel, int position) {
                playChannel(channel, position);
                setMenuVisible(false, false);
            }

            @Override
            public void onToggleFavorite(Channel channel) {
                boolean added = storage.toggleFavorite(channel.id);
                Toast.makeText(MainActivity.this,
                        added ? "زێدەبوو بۆ دڵخوازان" : "ژ دڵخوازان هاتە لادان",
                        Toast.LENGTH_SHORT).show();
                rebuildGroups();
                if (GRP_FAV.equals(selectedGroup)) applyFilter();
            }
        });
        rvChannels.setAdapter(channelAdapter);
    }

    private void setupListeners() {
        btnFit.setOnClickListener(v -> {
            String label = playerController.cycleResizeMode();
            btnFit.setText(label);
            showInfoBarTemp();
        });

        btnSrcFirebase.setOnClickListener(v -> switchSource("firebase"));
        btnSrcJson.setOnClickListener(v -> switchSource("json"));

        btnToggleGroups.setOnClickListener(v -> {
            boolean show = colGroups.getVisibility() != View.VISIBLE;
            colGroups.setVisibility(show ? View.VISIBLE : View.GONE);
            if (show) rvGroups.requestFocus();
            resetMenuTimer();
        });

        etSearch.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {}
            @Override
            public void afterTextChanged(Editable s) {
                applyFilter();
                resetMenuTimer();
            }
        });
    }

    private void switchSource(String source) {
        if (source.equals(storage.getSelectedSource())) return;
        storage.setSelectedSource(source);
        Toast.makeText(this, "ژێدەر هاتە گوهۆڕین بۆ " + source.toUpperCase(), Toast.LENGTH_SHORT).show();
        selectedGroup = GRP_ALL;
        loadSource(source);
    }

    private void loadSource(String source) {
        btnSrcFirebase.setActivated("firebase".equals(source));
        btnSrcJson.setActivated("json".equals(source));
        loaderBox.setVisibility(View.VISIBLE);
        tvLoader.setText("تکایە چاڤەڕێ بە...");

        repository.fetchChannels(source, new ChannelRepository.LoadCallback() {
            @Override
            public void onSuccess(List<Channel> channels, boolean fromCache) {
                if (isFinishing() || isDestroyed()) return;
                if (fromCache) {
                    Toast.makeText(MainActivity.this,
                            "ئینتەرنێت یا خاڤە، کەناڵێن سەیڤکری هاتنە ڤەکرن",
                            Toast.LENGTH_SHORT).show();
                }
                allChannels.clear();
                allChannels.addAll(channels);
                rebuildGroups();
                applyFilter();

                int lastId = storage.getLastChannelId();
                int target = 0;
                for (int i = 0; i < filteredChannels.size(); i++) {
                    if (filteredChannels.get(i).id == lastId) {
                        target = i;
                        break;
                    }
                }
                if (!filteredChannels.isEmpty()) {
                    playChannel(filteredChannels.get(target), target);
                } else if (!allChannels.isEmpty()) {
                    selectedGroup = GRP_ALL;
                    applyFilter();
                    playChannel(filteredChannels.get(0), 0);
                } else {
                    loaderBox.setVisibility(View.GONE);
                }
            }

            @Override
            public void onError(String message) {
                if (isFinishing() || isDestroyed()) return;
                loaderBox.setVisibility(View.GONE);
                Toast.makeText(MainActivity.this, message, Toast.LENGTH_LONG).show();
            }
        });
    }

    private void rebuildGroups() {
        Map<String, Integer> counts = new LinkedHashMap<>();
        counts.put(GRP_ALL, allChannels.size());
        counts.put(GRP_FAV, storage.getFavorites().size());
        for (Channel ch : allChannels) {
            int c = counts.containsKey(ch.group) ? counts.get(ch.group) : 0;
            counts.put(ch.group, c + 1);
        }
        if (!counts.containsKey(selectedGroup)) selectedGroup = GRP_ALL;
        btnToggleGroups.setText(selectedGroup);

        List<GroupAdapter.GroupItem> list = new ArrayList<>();
        for (Map.Entry<String, Integer> e : counts.entrySet()) {
            list.add(new GroupAdapter.GroupItem(e.getKey(), e.getValue()));
        }
        groupAdapter.submitList(list, selectedGroup);
    }

    private void applyFilter() {
        String query = etSearch.getText() == null ? "" : etSearch.getText().toString().trim().toLowerCase();
        filteredChannels.clear();
        for (Channel ch : allChannels) {
            boolean matchGroup;
            if (GRP_ALL.equals(selectedGroup)) matchGroup = true;
            else if (GRP_FAV.equals(selectedGroup)) matchGroup = storage.isFavorite(ch.id);
            else matchGroup = selectedGroup.equals(ch.group);

            if (matchGroup && (query.isEmpty() || ch.name.toLowerCase().contains(query))) {
                filteredChannels.add(ch);
            }
        }
        channelAdapter.submitList(filteredChannels, currentChannel != null ? currentChannel.id : -1);
    }

    private void playChannel(Channel ch, int index) {
        currentChannel = ch;
        currentPlayIndex = index;
        storage.setLastChannelId(ch.id);
        tvLoader.setText("لۆدینگ " + ch.name + "...");
        tvIbName.setText(ch.name);
        tvIbRes.setText("---");
        tvIbCodec.setText("---");
        btnFit.setText(playerController.getResizeLabel());

        if (ch.logo != null && !ch.logo.trim().isEmpty()) {
            Glide.with(this).load(ch.logo).override(96, 96).centerInside()
                    .placeholder(android.R.drawable.ic_media_play).into(ivIbLogo);
        } else {
            ivIbLogo.setImageResource(android.R.drawable.ic_media_play);
        }

        channelAdapter.setPlayingId(ch.id);
        showInfoBarTemp();
        playerController.play(ch);
    }

    private void setMenuVisible(boolean show, boolean showGroups) {
        menuOverlay.setVisibility(show ? View.VISIBLE : View.GONE);
        colGroups.setVisibility(show && showGroups ? View.VISIBLE : View.GONE);
        if (show) {
            infoBar.setVisibility(View.GONE);
            uiHandler.removeCallbacks(hideInfoBarTask);
            int focusIdx = Math.max(0, currentPlayIndex);
            focusChannelAt(focusIdx);
            resetMenuTimer();
        } else {
            uiHandler.removeCallbacks(hideMenuTask);
            showInfoBarTemp();
        }
    }

    private void focusChannelAt(int pos) {
        if (filteredChannels.isEmpty()) return;
        int safePos = Math.max(0, Math.min(pos, filteredChannels.size() - 1));
        LinearLayoutManager lm = (LinearLayoutManager) rvChannels.getLayoutManager();
        if (lm != null) lm.scrollToPositionWithOffset(safePos, 120);
        rvChannels.post(() -> {
            RecyclerView.ViewHolder vh = rvChannels.findViewHolderForAdapterPosition(safePos);
            if (vh != null) vh.itemView.requestFocus();
        });
    }

    private void showInfoBarTemp() {
        infoBar.setVisibility(View.VISIBLE);
        uiHandler.removeCallbacks(hideInfoBarTask);
        uiHandler.postDelayed(hideInfoBarTask, 6_000);
    }

    private void resetMenuTimer() {
        uiHandler.removeCallbacks(hideMenuTask);
        if (menuOverlay.getVisibility() == View.VISIBLE && !etSearch.hasFocus()) {
            uiHandler.postDelayed(hideMenuTask, 12_000);
        }
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (event.getAction() == KeyEvent.ACTION_DOWN) {
            int code = event.getKeyCode();
            boolean menuOpen = menuOverlay.getVisibility() == View.VISIBLE;

            if (!menuOpen) {
                if (code == KeyEvent.KEYCODE_DPAD_CENTER || code == KeyEvent.KEYCODE_ENTER) {
                    setMenuVisible(true, false);
                    return true;
                } else if (code == KeyEvent.KEYCODE_DPAD_UP) {
                    if (currentPlayIndex < filteredChannels.size() - 1) {
                        playChannel(filteredChannels.get(currentPlayIndex + 1), currentPlayIndex + 1);
                    }
                    return true;
                } else if (code == KeyEvent.KEYCODE_DPAD_DOWN) {
                    if (currentPlayIndex > 0) {
                        playChannel(filteredChannels.get(currentPlayIndex - 1), currentPlayIndex - 1);
                    }
                    return true;
                } else if (code == KeyEvent.KEYCODE_DPAD_LEFT || code == KeyEvent.KEYCODE_DPAD_RIGHT) {
                    showInfoBarTemp();
                    btnFit.requestFocus();
                    return true;
                }
            } else {
                resetMenuTimer();
                if (code == KeyEvent.KEYCODE_BACK) {
                    if (colGroups.getVisibility() == View.VISIBLE) {
                        colGroups.setVisibility(View.GONE);
                        focusChannelAt(currentPlayIndex);
                    } else {
                        setMenuVisible(false, false);
                    }
                    return true;
                } else if (code == KeyEvent.KEYCODE_DPAD_LEFT && rvChannels.hasFocus()) {
                    colGroups.setVisibility(View.VISIBLE);
                    rvGroups.requestFocus();
                    return true;
                } else if (code == KeyEvent.KEYCODE_DPAD_RIGHT && rvGroups.hasFocus()) {
                    colGroups.setVisibility(View.GONE);
                    focusChannelAt(currentPlayIndex);
                    return true;
                }
            }
        }
        return super.dispatchKeyEvent(event);
    }

    @Override
    protected void onStart() {
        super.onStart();
        if (currentChannel != null) {
            playerController.play(currentChannel);
        }
    }

    @Override
    protected void onStop() {
        super.onStop();
        playerController.release(); // Free MediaCodec decoder on low-RAM TV boxes
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        repository.cancel();
        uiHandler.removeCallbacksAndMessages(null);
        playerController.release();
    }
}
