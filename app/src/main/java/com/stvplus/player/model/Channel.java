
package com.stvplus.player.model;

public class Channel {
    public int id;
    public String name;
    public String url;
    public String logo;
    public String group;
    public String type;
    public String referer;
    public String userAgent;
    public String drmKeyId;
    public String drmKey;
    public String watermark;
    public String ticker;
    public String epg;
    public String epgImage;
    public String bannerText;
    public String bannerImg;
    public String radioBg;

    public boolean hasClearKey() {
        return drmKeyId != null && !drmKeyId.trim().isEmpty()
                && drmKey != null && !drmKey.trim().isEmpty();
    }

    public boolean isRadio() {
        String t = type == null ? "" : type.toLowerCase();
        String n = name == null ? "" : name.toLowerCase();
        return t.equals("radio") || t.equals("audio") || n.contains("radio") || n.contains("fm");
    }
}
