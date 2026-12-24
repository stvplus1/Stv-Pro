package com.stvplus.player.ui;

import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import androidx.annotation.NonNull;
import androidx.recyclerview.widget.RecyclerView;
import com.stvplus.player.R;
import java.util.ArrayList;
import java.util.List;

public class GroupAdapter extends RecyclerView.Adapter<GroupAdapter.VH> {
    public static class GroupItem {
        public final String name;
        public final int count;
        public GroupItem(String name, int count) {
            this.name = name;
            this.count = count;
        }
    }

    public interface OnGroupSelected {
        void onSelect(GroupItem item, int position);
    }

    private final List<GroupItem> items = new ArrayList<>();
    private final OnGroupSelected listener;
    private String selectedGroup = "هەمی";

    public GroupAdapter(OnGroupSelected listener) {
        this.listener = listener;
    }

    public void submitList(List<GroupItem> list, String selectedGroup) {
        this.items.clear();
        this.items.addAll(list);
        this.selectedGroup = selectedGroup;
        notifyDataSetChanged();
    }

    @NonNull
    @Override
    public VH onCreateViewHolder(@NonNull ViewGroup parent, int viewType) {
        View v = LayoutInflater.from(parent.getContext()).inflate(R.layout.item_group, parent, false);
        return new VH(v);
    }

    @Override
    public void onBindViewHolder(@NonNull VH h, int pos) {
        GroupItem item = items.get(pos);
        h.tvName.setText(item.name);
        h.tvCount.setText(String.valueOf(item.count));
        h.itemView.setActivated(item.name.equals(selectedGroup));
        h.itemView.setOnClickListener(v -> {
            selectedGroup = item.name;
            notifyDataSetChanged();
            listener.onSelect(item, h.getBindingAdapterPosition());
        });
    }

    @Override
    public int getItemCount() {
        return items.size();
    }

    static class VH extends RecyclerView.ViewHolder {
        TextView tvName, tvCount;
        VH(@NonNull View v) {
            super(v);
            tvName = v.findViewById(R.id.tvGroupName);
            tvCount = v.findViewById(R.id.tvGroupCount);
        }
    }
}
