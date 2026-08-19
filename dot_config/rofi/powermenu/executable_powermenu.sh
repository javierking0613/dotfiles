#!/usr/bin/env bash

## Author : Aditya Shakya (adi1090x)
## Github : @adi1090x
#
## Rofi   : Power Menu

# Current Theme
dir="$HOME/.config/rofi/powermenu"
theme='menu'

# CMDs
uptime="$(uptime -p | sed -e 's/up //g' \
	-e 's/days/天/' \
	-e 's/day/天/' \
	-e 's/hours/小时/g' \
	-e 's/hour/小时/g' \
	-e 's/minutes/分钟/g' \
	-e 's/minute/分钟/g' \
	-e 's/, //g' \
	-e 's/^[[:space:]]*//')"

# Options
shutdown=''
reboot=''
lock=''
suspend=''
logout=''
yes=''
no=''

# Rofi CMD
rofi_cmd() {
	rofi -dmenu \
		-mesg "已运行 $uptime" \
		-theme ${dir}/${theme}.rasi
}

# Confirmation CMD
confirm_cmd() {
	local action="$1"
	local prompt="你确定要${action}吗？"
	rofi -dmenu \
		-a 0 \
		-u 1 \
		-p '确认操作' \
		-mesg "$prompt" \
		-theme ${dir}/shared/confirm.rasi
}

# Ask for confirmation
confirm_exit() {
	local action="$1"
	echo -e "$yes\n$no" | confirm_cmd "$action"
}

# Pass variables to rofi dmenu
run_rofi() {
	echo -e "$lock\n$reboot\n$shutdown\n$suspend\n$logout" | rofi_cmd
}

# Execute Command
run_cmd() {
	local action_type="$1"
	local action_name=""

	case "$action_type" in
		'--shutdown')	action_name="关机" ;;
		'--reboot')	    action_name="重启" ;;
		'--logout')	    action_name="注销" ;;
		'--suspend')	action_name="睡眠" ;;
	esac

	selected="$(confirm_exit "$action_name")"
	[[ "$selected" == "$no" ]] && return 1

	if [[ $action_type == '--shutdown' ]]; then
		systemctl poweroff
	elif [[ $action_type == '--reboot' ]]; then
		systemctl reboot
	elif [[ $action_type == '--suspend' ]]; then
		amixer set Master mute 2>/dev/null
		systemctl suspend
		amixer set Master unmute 2>/dev/null
		exit 0
	elif [[ $action_type == '--logout' ]]; then
		niri msg action quit
	fi
}

# Actions
while true; do
	chosen="$(run_rofi)"
	case ${chosen} in
    	$shutdown)	run_cmd --shutdown ;;
    	$reboot)	run_cmd --reboot ;;
    	$lock)		hyprlock && break ;;
    	$logout)	run_cmd --logout && break;;
    	$suspend)	run_cmd --suspend ;;
		*)		    break ;;
	esac
done
