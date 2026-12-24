package com.stvplus.player.ui;

import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ImageView;
import android.widget.TextView;
import androidx.annotation.NonNull;
import androidx.recyclerview.widget.RecyclerView;
import com.bumptech.glide.Glide;
import com.bumptech.glide.load.engine.DiskCacheStrategy;
import com.stvplus.player.R;
import com.stvplus.player.model.Channel;
import java.util.ArrayList;
import java.util.List;

public class ChannelAdapter extends RecyclerView.Adapter<ChannelAdapter.VH> {
    public interface OnChannelAction {
        void onPlay(Channel channel, int position);
        void onToggleFavorite(Channel channel);
    }

    private final List<Channel> items = new ArrayList<>();
    private final OnChannelAction listener;
    private int playingId = -1;

    public ChannelAdapter(OnChannelAction listener) {
        this.listener = listener;
    }

    public void submitList(List<Channel> list, int playingId) {
        this.items.clear();
        this.items.addAll(list);
        this.playingId = playingId;
        notifyDataSetChanged();
    }

    public void setPlayingId(int playingId) {
        this.playingId = playingId;
        notifyDataSetChanged();
    }

    @NonNull
    @Override
    public VH onCreateViewHolder(@NonNull ViewGroup parent, int viewType) {
        View v = LayoutInflater.from(parent.getContext()).inflate(R.layout.item_channel, parent, false);
        return new VH(v);
    }

    @Override
    public void onBindViewHolder(@NonNull VH h, int pos) {
        Channel ch = items.get(pos);
        h.tvName.setText(ch.name);
        boolean isPlaying = ch.id == playingId;
        h.itemView.setActivated(isPlaying);
        h.tvArrow.setVisibility(isPlaying ? View.VISIBLE : View.INVISIBLE);

        if (ch.logo != null && !ch.logo.trim().isEmpty()) {
            Glide.with(h.itemView.getContext())
                    .load(ch.logo)
                    .override(96, 96)
                    .centerInside()
                    .diskCacheStrategy(DiskCacheStrategy.AUTOMATIC)
                    .placeholder(android.R.drawable.ic_media_play)
                    .error(android.R.drawable.ic_media_play)
                    .into(h.ivLogo);
        } else {
            Glide.with(h.itemView.getContext()).clear(h.ivLogo);
            h.ivLogo.setImageResource(android.R.drawable.ic_media_play);
        }

        h.itemView.setOnClickListener(v -> listener.onPlay(ch, h.getBindingAdapterPosition()));
        h.itemView.setOnLongClickListener(v -> {
            listener.onToggleFavorite(ch);
            return true;
        });
    }

    @Override
    public int getItemCount() {
        return items.size();
    }

    static class VH extends RecyclerView.ViewHolder {
        ImageView ivLogo;
        TextView tvName, tvArrow;
        VH(@NonNull View v) {
            super(v);
            ivLogo = v.findViewById(R.id.ivChLogo);
            tvName = v.findViewById(R.id.tvChName);
            tvArrow = v.findViewById(R.id.tvChArrow);
        }
    }
}
