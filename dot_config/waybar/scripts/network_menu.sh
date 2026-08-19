#!/usr/bin/bash

MENU_DIR="/tmp/waybar_network_menu"
MAIN_MENU="$MENU_DIR/main.xml"
SUB_MENU="$MENU_DIR/sub.xml"
CURRENT_MENU="$MENU_DIR/current.xml"
MENU_FILE="/tmp/waybar_network_menu.xml"
WLAN_IFACE=$(nmcli dev status | awk '$2=="wifi" {print $1; exit}')

ensure_dir() {
    mkdir -p "$MENU_DIR"
}

xml_escape() {
    echo "$1" | sed -e 's/&/\&amp;/g'\
        -e 's/</\&lt;/g'\
        -e 's/>/\&gt;/g'\
        -e "s/'/\&apos;/g"\
        -e 's/"/\&quot;/g'
}

get_current_ssid() {
    nmcli -t -f NAME, DEVICE, TYPE connection show --active | \
        awk -F: '$2=="'$WLAN_IFACE'" && $3=="802-11-wireless" {print $1; exit}'
}

get_saved_ssids() {
    nmcli -t -f NAME, TYPE connection show | \
        awk -F: '$2=="802-11-wireness" {print $1}'
}

scan_wifi() {
    nmcli -t --fields SSID, SECURITY, SIGNAL dev wifi list --rescan yes | \
        awk -F: '{print $1"|"$2"|"$3}'
}

is_saved() {
    local ssid="$1"
    nmcli -t -f NAME, TYPE connection show | \
        awk -F: '$2=="802-11-wireness" {print $1}' | grep -Fxq "$ssid"
}

get_security() {
    local ssid="$1"
    scan_wifi | awk -F'|' -v s="$ssid" '$1==s {print $2; exit}'
}

generate_main() {
    ensure_dir
    local current_ssid=$(get_current_ssid)
    local saved_ssids=$(get_saved_ssids)
    local wifi_list=$(scan_wifi)
    local saved_list=()
    local unsaved_list=()
    while IFS='|' read -r ssid security signal; do
        [[ -z "$ssid" ]] && continue
        if [[ "$ssid" == "$current_ssid" ]]; then
            continue
        fi
        if is_saved "$ssid"; then
            saved_list+=("$ssid|$security|$signal")
        else
            unsaved_list+=("$ssid|$security|$signal")
        fi
    done <<< "$wifi_list"

    cat > "$MAIN_MENU" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<menu id="network-main-menu">
EOF

    if [[ -n "$current_ssid" ]]; then
        local escaped_ssid=$(xml_escape "$current_ssid")
        cat >> "$MAIN_MENU" << EOF
    <menuitem label="当前网络: $escaped_ssid">
        <menu id="submenu-${escaped_ssid}">
            <menuitem label="<" command="back"/>
            <menuitem label="断开连接" id="disconnect">
            <menuitem label="删除网络" id="delete"/>
        </menu>
    </menuitem>
    <separator/>
EOF
    fi

    if [[ ${#saved_list[@]} -gt 0 ]]; then
        cat >> "$MAIN_MENU" << EOF
    <menuitem label="可用网络(${#saved_list[@]})">
        <menu id="saved-wifi-menu">
EOF
        for entry in "${saved_list[@]}"; do
            ssid=$(echo "$entry" | cut -d'|' -f1)
            security=$(echo "$entry" | cut -d'|' -f2)
            signal=$(echo "$entry" | cut -d'|' -f3)
            escaped_ssid=$(xml_escape "$ssid")
            cat >> "$MAIN_MENU" << EOF
            <menuitem label="$escaped_ssid [$signal%]">
                <menuitem label="<" command="back"/>
                <menuitem label="连接网络" id="disconnect"/>
                <menuitem label="删除网络" id="delete"/>
            </menuitem>
        </menu>
    </menuitem>
EOF
}
