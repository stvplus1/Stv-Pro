
package com.stvplus.player.data;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.HashSet;
import java.util.Set;

public class StorageManager {
    private static final String PREF_NAME = "stvplus_prefs";
    private static final String KEY_SOURCE = "selected_source";
    private static final String KEY_LAST_CH = "last_channel_id";
    private static final String KEY_LAST_GRP = "last_group_name";
    private static final String KEY_FAVS = "fav_channel_ids";

    private final SharedPreferences prefs;

    public StorageManager(Context context) {
        this.prefs = context.getApplicationContext().getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE);
    }

    public String getSelectedSource() {
        return prefs.getString(KEY_SOURCE, "firebase");
    }

    public void setSelectedSource(String source) {
        prefs.edit().putString(KEY_SOURCE, source).apply();
    }

    public int getLastChannelId() {
        return prefs.getInt(KEY_LAST_CH, -1);
    }

    public void setLastChannelId(int id) {
        prefs.edit().putInt(KEY_LAST_CH, id).apply();
    }

    public String getLastGroupName() {
        return prefs.getString(KEY_LAST_GRP, "هەمی");
    }

    public void setLastGroupName(String group) {
        prefs.edit().putString(KEY_LAST_GRP, group).apply();
    }

    public Set<String> getFavorites() {
        return new HashSet<>(prefs.getStringSet(KEY_FAVS, new HashSet<>()));
    }

    public boolean toggleFavorite(int channelId) {
        Set<String> favs = getFavorites();
        String key = String.valueOf(channelId);
        boolean added;
        if (favs.contains(key)) {
            favs.remove(key);
            added = false;
        } else {
            favs.add(key);
            added = true;
        }
        prefs.edit().putStringSet(KEY_FAVS, favs).apply();
        return added;
    }

    public boolean isFavorite(int channelId) {
        return prefs.getStringSet(KEY_FAVS, new HashSet<>()).contains(String.valueOf(channelId));
    }
}
