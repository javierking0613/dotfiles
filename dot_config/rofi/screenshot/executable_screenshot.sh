#!/bin/bash

# Current Theme
dir="$HOME/.config/rofi/screenshot"
theme='menu'

# Screenshots output
SCREENSHOT_DIR="$HOME/Media/Pictures/Screenshots"

# Options
fullscreen=''
region=''
window=''

# Rofi CMD
rofi_cmd() {
    rofi -dmenu \
        -theme ${dir}/${theme}
}

# Pass variables to rofi dmenu
run_rofi() {
	echo -e "$fullscreen\n$region\n$window" | rofi_cmd
}

# Execute Command
run_cmd() {
    local mode="$1"
    sleep 0.1
    case "$mode" in
        'fullscreen')
            hyprshot -m active -m output -o "$SCREENSHOT_DIR"
            ;;
        'region')
            hyprshot -m region -o "$SCREENSHOT_DIR"
            ;;
        'window')
            hyprshot -m window -o "$SCREENSHOT_DIR"
            ;;
        *)
            return 1
            ;;
    esac
}

# Actions
while true; do
    chosen="$(run_rofi)"
    case "$chosen" in
        "$fullscreen") run_cmd "fullscreen"; break ;;
        "$region") run_cmd "region"; break ;;
        "$window") run_cmd "window"; break ;;
        *) break ;;
    esac
done
