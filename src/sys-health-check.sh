#!/usr/bin/env bash
# ============================================================================
# SYS-HEALTH-CHECK - Interactive System Health Dashboard
# ============================================================================
# A real-time, cyberpunk-style TUI dashboard for monitoring system health
# Dependencies: tput, grep, awk, free, df, uptime, sed (standard tools)
# ============================================================================

# Exit on undefined variable
set -u

# ============================================================================
# COLOR PALETTE & STYLE DEFINITIONS
# ============================================================================
# Neon Green (good), Yellow (warning), Red (critical)

init_colors() {
    # Colors
    GREEN=$(tput setaf 2)
    YELLOW=$(tput setaf 3)
    RED=$(tput setaf 1)
    CYAN=$(tput setaf 6)
    MAGENTA=$(tput setaf 5)
    WHITE=$(tput setaf 7)
    BOLD=$(tput bold)
    RESET=$(tput sgr0)
}

# ============================================================================
# CLEANUP & SIGNAL HANDLING
# ============================================================================

cleanup() {
    # Restore cursor
    tput cnorm
    # Clear screen
    clear
    echo "${GREEN}SYS-HEALTH-CHECK terminated. Goodbye!${RESET}"
    exit 0
}

# Trap signals for clean exit
trap cleanup EXIT INT TERM

# ============================================================================
# UTILITY FUNCTIONS
# ============================================================================

# Get terminal dimensions
get_term_size() {
    TERM_WIDTH=$(tput cols)
    TERM_HEIGHT=$(tput lines)
}

# Move cursor to position
move_cursor() {
    tput cup "$1" "$2"
}

# Clear line
clear_line() {
    printf "%${TERM_WIDTH}s" " "
}

# Draw a horizontal line with box-drawing characters
draw_horizontal_line() {
    local width=$1
    local char=$2
    printf "%${width}s" | sed "s/ /$char/g"
}

# Create a progress bar
progress_bar() {
    local percent=$1
    local width=$2
    local filled=$((percent * width / 100))
    local empty=$((width - filled))
    
    printf "["
    if [ "$filled" -gt 0 ]; then
        printf "%${filled}s" | sed 's/ /|/g'
    fi
    if [ "$empty" -gt 0 ]; then
        printf "%${empty}s" | sed 's/ /./g'
    fi
    printf "]"
}

# Get color based on percentage threshold
get_color_by_percent() {
    local percent=$1
    if [ "$percent" -ge 80 ]; then
        echo "$RED"
    elif [ "$percent" -ge 60 ]; then
        echo "$YELLOW"
    else
        echo "$GREEN"
    fi
}

# ============================================================================
# SYSTEM DATA COLLECTION
# ============================================================================

get_cpu_load() {
    # Get load averages (1m, 5m, 15m)
    read -r load1 load5 load15 _ < /proc/loadavg
    CPU_LOAD_1=$load1
    CPU_LOAD_5=$load5
    CPU_LOAD_15=$load15
    
    # Get number of CPU cores for percentage calculation
    CPU_CORES=$(grep -c ^processor /proc/cpuinfo 2>/dev/null || echo 1)
    
    # Calculate load percentage (load / cores * 100)
    # Use awk for floating point math
    CPU_PERCENT=$(echo "$CPU_LOAD_1 $CPU_CORES" | awk '{printf "%.0f", ($1 / $2) * 100}')
    [ "$CPU_PERCENT" -gt 100 ] && CPU_PERCENT=100
}

get_memory_info() {
    # Parse /proc/meminfo for memory stats
    local mem_total mem_available
    mem_total=$(grep MemTotal /proc/meminfo | awk '{print $2}')
    mem_available=$(grep MemAvailable /proc/meminfo | awk '{print $2}')
    
    MEM_TOTAL_MB=$((mem_total / 1024))
    MEM_USED_MB=$(((mem_total - mem_available) / 1024))
    # Protect against division by zero
    if [ "$MEM_TOTAL_MB" -gt 0 ]; then
        MEM_PERCENT=$((MEM_USED_MB * 100 / MEM_TOTAL_MB))
    else
        MEM_PERCENT=0
    fi
}

get_disk_info() {
    # Get root (/) disk usage
    read -r _ _ disk_used disk_avail disk_percent _ <<< "$(df -BM / | tail -1)"
    DISK_USED=$(echo "$disk_used" | tr -d 'M')
    DISK_AVAIL=$(echo "$disk_avail" | tr -d 'M')
    DISK_TOTAL=$((DISK_USED + DISK_AVAIL))
    DISK_PERCENT=$(echo "$disk_percent" | tr -d '%')
}

get_network_info() {
    # Get network interface stats (RX/TX bytes)
    local iface
    # Find primary network interface (not lo)
    iface=$(ip route 2>/dev/null | grep default | awk '{print $5}' | head -1)
    
    if [ -n "$iface" ] && [ -f "/sys/class/net/$iface/statistics/rx_bytes" ]; then
        NET_RX_BYTES=$(cat "/sys/class/net/$iface/statistics/rx_bytes")
        NET_TX_BYTES=$(cat "/sys/class/net/$iface/statistics/tx_bytes")
        NET_RX_MB=$((NET_RX_BYTES / 1024 / 1024))
        NET_TX_MB=$((NET_TX_BYTES / 1024 / 1024))
        NET_IFACE=$iface
    else
        NET_RX_MB=0
        NET_TX_MB=0
        NET_IFACE="N/A"
    fi
    
    # Get IP address
    IP_ADDR=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "N/A")
    [ -z "$IP_ADDR" ] && IP_ADDR="N/A"
}

get_uptime_info() {
    # Get system uptime
    local uptime_sec
    uptime_sec=$(cat /proc/uptime | awk '{print int($1)}')
    
    local days hours minutes
    days=$((uptime_sec / 86400))
    hours=$(((uptime_sec % 86400) / 3600))
    minutes=$(((uptime_sec % 3600) / 60))
    
    UPTIME_STR="${days}d ${hours}h ${minutes}m"
}

# ============================================================================
# DRAWING FUNCTIONS
# ============================================================================

draw_header() {
    local title="SYS-HEALTH COMMANDER"
    local title_len=${#title}
    local padding=$(( (TERM_WIDTH - title_len - 4) / 2 ))
    
    move_cursor 0 0
    echo -n "${CYAN}${BOLD}"
    printf "%${padding}s" ""
    echo "╔═$(draw_horizontal_line $((title_len + 2)) '═')═╗"
    
    move_cursor 1 0
    printf "%${padding}s" ""
    echo "║  ${MAGENTA}${title}${CYAN}  ║"
    
    move_cursor 2 0
    printf "%${padding}s" ""
    echo "╚═$(draw_horizontal_line $((title_len + 2)) '═')═╝"
    echo -n "${RESET}"
}

draw_cpu_panel() {
    local row=4
    local width=60
    local padding=$(( (TERM_WIDTH - width) / 2 ))
    local color
    color=$(get_color_by_percent "$CPU_PERCENT")
    
    move_cursor "$row" 0
    printf "%${padding}s" ""
    echo "${CYAN}╔═ ${WHITE}${BOLD}CPU LOAD${RESET}${CYAN} $(draw_horizontal_line 48 '═')╗${RESET}"
    
    move_cursor $((row + 1)) 0
    printf "%${padding}s" ""
    echo -n "${CYAN}║${RESET}  Load Avg: ${BOLD}${CPU_LOAD_1}${RESET} (1m) ${CPU_LOAD_5} (5m) ${CPU_LOAD_15} (15m)     "
    echo "${CYAN}║${RESET}"
    
    move_cursor $((row + 2)) 0
    printf "%${padding}s" ""
    echo -n "${CYAN}║${RESET}  ${color}$(progress_bar "$CPU_PERCENT" 40)${RESET} ${BOLD}${CPU_PERCENT}%${RESET}       ${CYAN}║${RESET}"
    
    move_cursor $((row + 3)) 0
    printf "%${padding}s" ""
    echo "${CYAN}╚$(draw_horizontal_line 58 '═')╝${RESET}"
}

draw_memory_panel() {
    local row=8
    local width=60
    local padding=$(( (TERM_WIDTH - width) / 2 ))
    local color
    color=$(get_color_by_percent "$MEM_PERCENT")
    
    move_cursor "$row" 0
    printf "%${padding}s" ""
    echo "${CYAN}╔═ ${WHITE}${BOLD}MEMORY${RESET}${CYAN} $(draw_horizontal_line 50 '═')╗${RESET}"
    
    move_cursor $((row + 1)) 0
    printf "%${padding}s" ""
    printf "${CYAN}║${RESET}  Used: ${BOLD}%5d MB${RESET} / %5d MB                        ${CYAN}║${RESET}\n" "$MEM_USED_MB" "$MEM_TOTAL_MB"
    
    move_cursor $((row + 2)) 0
    printf "%${padding}s" ""
    echo -n "${CYAN}║${RESET}  ${color}$(progress_bar "$MEM_PERCENT" 40)${RESET} ${BOLD}${MEM_PERCENT}%${RESET}       ${CYAN}║${RESET}"
    
    move_cursor $((row + 3)) 0
    printf "%${padding}s" ""
    echo "${CYAN}╚$(draw_horizontal_line 58 '═')╝${RESET}"
}

draw_disk_panel() {
    local row=12
    local width=60
    local padding=$(( (TERM_WIDTH - width) / 2 ))
    local color
    color=$(get_color_by_percent "$DISK_PERCENT")
    
    move_cursor "$row" 0
    printf "%${padding}s" ""
    echo "${CYAN}╔═ ${WHITE}${BOLD}DISK (/)${RESET}${CYAN} $(draw_horizontal_line 48 '═')╗${RESET}"
    
    move_cursor $((row + 1)) 0
    printf "%${padding}s" ""
    printf "${CYAN}║${RESET}  Used: ${BOLD}%5d MB${RESET} / %5d MB                        ${CYAN}║${RESET}\n" "$DISK_USED" "$DISK_TOTAL"
    
    move_cursor $((row + 2)) 0
    printf "%${padding}s" ""
    echo -n "${CYAN}║${RESET}  ${color}$(progress_bar "$DISK_PERCENT" 40)${RESET} ${BOLD}${DISK_PERCENT}%${RESET}       ${CYAN}║${RESET}"
    
    move_cursor $((row + 3)) 0
    printf "%${padding}s" ""
    echo "${CYAN}╚$(draw_horizontal_line 58 '═')╝${RESET}"
}

draw_network_panel() {
    local row=16
    local width=60
    local padding=$(( (TERM_WIDTH - width) / 2 ))
    
    move_cursor "$row" 0
    printf "%${padding}s" ""
    echo "${CYAN}╔═ ${WHITE}${BOLD}NETWORK / UPTIME${RESET}${CYAN} $(draw_horizontal_line 40 '═')╗${RESET}"
    
    move_cursor $((row + 1)) 0
    printf "%${padding}s" ""
    printf "${CYAN}║${RESET}  Interface: ${BOLD}%-10s${RESET} IP: ${GREEN}%-18s${RESET}  ${CYAN}║${RESET}\n" "$NET_IFACE" "$IP_ADDR"
    
    move_cursor $((row + 2)) 0
    printf "%${padding}s" ""
    printf "${CYAN}║${RESET}  RX: ${BOLD}%8d MB${RESET}  TX: ${BOLD}%8d MB${RESET}               ${CYAN}║${RESET}\n" "$NET_RX_MB" "$NET_TX_MB"
    
    move_cursor $((row + 3)) 0
    printf "%${padding}s" ""
    printf "${CYAN}║${RESET}  Uptime: ${YELLOW}${BOLD}%-20s${RESET}                    ${CYAN}║${RESET}\n" "$UPTIME_STR"
    
    move_cursor $((row + 4)) 0
    printf "%${padding}s" ""
    echo "${CYAN}╚$(draw_horizontal_line 58 '═')╝${RESET}"
}

draw_footer() {
    local row=22
    local width=60
    local padding=$(( (TERM_WIDTH - width) / 2 ))
    
    move_cursor "$row" 0
    printf "%${padding}s" ""
    echo "${WHITE}${BOLD}[q]${RESET} Quit   ${WHITE}${BOLD}[r]${RESET} Refresh                              ${CYAN}v1.0.0${RESET}"
}

# ============================================================================
# MAIN DASHBOARD LOOP
# ============================================================================

main() {
    # Initialize colors
    init_colors
    
    # Hide cursor
    tput civis
    
    # Clear screen
    clear
    
    # Main loop
    while true; do
        # Get terminal size
        get_term_size
        
        # Collect system data
        get_cpu_load
        get_memory_info
        get_disk_info
        get_network_info
        get_uptime_info
        
        # Draw interface
        draw_header
        draw_cpu_panel
        draw_memory_panel
        draw_disk_panel
        draw_network_panel
        draw_footer
        
        # Wait for input (1 second timeout)
        if read -r -t 1 -n 1 key; then
            case "$key" in
                q|Q)
                    break
                    ;;
                r|R)
                    clear
                    continue
                    ;;
            esac
        fi
    done
}

# Run main function
main
