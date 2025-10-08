#!/bin/bash

# ===========================
# Mawari Node Manager v2.0 - Optimized
# ===========================

# Цвета
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'

# Базовые переменные
SCRIPT_VERSION="2.0.0"
WORKDIR="$HOME/mawari"
ENV_FILE="$WORKDIR/.env"
LOG_FILE="$WORKDIR/mawari.log"
BACKUP_DIR="$WORKDIR/backups"
CONTAINER_NAME="mawari"
DEFAULT_IMAGE="us-east4-docker.pkg.dev/mawarinetwork-dev/mwr-net-d-car-uses4-public-docker-registry-e62e/mawari-node:latest"

# Функция логирования
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

# Функция вывода сообщений
print_success() {
    echo -e "${GREEN}✓ $1${NC}"
    log "SUCCESS: $1"
}

print_error() {
    echo -e "${RED}✗ $1${NC}"
    log "ERROR: $1"
}

print_info() {
    echo -e "${YELLOW}➜ $1${NC}"
    log "INFO: $1"
}

print_warning() {
    echo -e "${YELLOW}⚠ $1${NC}"
    log "WARNING: $1"
}

# Проверка curl
check_curl() {
    if ! command -v curl &> /dev/null; then
        sudo apt update -qq
        sudo apt install -y curl
    fi
}

# Заголовок
print_header() {
    clear
    check_curl
    curl -s https://raw.githubusercontent.com/noxuspace/cryptofortochka/main/logo_club.sh | bash
    echo ""
    echo -e "${CYAN}╔════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║    Mawari Node Manager v${SCRIPT_VERSION}      ║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════╝${NC}"
    echo ""
}

# Проверка системных требований
check_requirements() {
    print_info "Проверка системных требований..."
    echo ""
    
    # CPU
    CPU_CORES=$(nproc)
    if [ $CPU_CORES -ge 4 ]; then
        print_success "CPU: $CPU_CORES ядер (рекомендуется: 4+)"
    else
        print_warning "CPU: $CPU_CORES ядер (рекомендуется: 4+)"
    fi
    
    # RAM
    RAM_GB=$(free -g | awk '/^Mem:/{print $2}')
    if [ $RAM_GB -ge 8 ]; then
        print_success "RAM: ${RAM_GB}GB (рекомендуется: 8GB+)"
    else
        print_warning "RAM: ${RAM_GB}GB (рекомендуется: 8GB+)"
    fi
    
    # Disk
    DISK_GB=$(df -BG / | awk 'NR==2 {print $4}' | sed 's/G//')
    if [ $DISK_GB -ge 50 ]; then
        print_success "Свободное место: ${DISK_GB}GB (рекомендуется: 50GB+)"
    else
        print_warning "Свободное место: ${DISK_GB}GB (рекомендуется: 50GB+)"
    fi
    
    echo ""
    read -p "Продолжить установку? (y/n): " continue_install
    if [[ "$continue_install" != "y" && "$continue_install" != "Y" ]]; then
        return 1
    fi
}

# Установка Docker
install_docker() {
    if ! command -v docker &> /dev/null; then
        print_info "Установка Docker..."
        curl -fsSL https://get.docker.com -o get-docker.sh
        sh get-docker.sh
        sudo usermod -aG docker "$USER"
        rm -f get-docker.sh
        sudo systemctl enable docker >/dev/null 2>&1 || true
        sudo systemctl start docker
        
        if [ -S /var/run/docker.sock ]; then
            sudo chmod 666 /var/run/docker.sock
        fi
        
        print_success "Docker установлен"
    else
        print_success "Docker уже установлен"
    fi
}

# Создание backup
create_backup() {
    mkdir -p "$BACKUP_DIR"
    TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    
    if [ -f "$ENV_FILE" ]; then
        cp "$ENV_FILE" "$BACKUP_DIR/.env_$TIMESTAMP"
        print_success "Backup создан: .env_$TIMESTAMP"
        log "Backup created: $BACKUP_DIR/.env_$TIMESTAMP"
    else
        print_warning "Нет файла .env для backup"
    fi
    
    # Удаление старых backup (оставляем последние 5)
    ls -t "$BACKUP_DIR"/.env_* 2>/dev/null | tail -n +6 | xargs -r rm
}

# Установка ноды
install_node() {
    print_header
    
    # Проверка требований
    check_requirements
    if [ $? -ne 0 ]; then
        return 1
    fi
    
    # Обновление системы
    print_info "Обновление системы..."
    sudo apt-get update -y && sudo apt-get upgrade -y
    sudo apt-get install -y apt-transport-https ca-certificates gnupg lsb-release
    
    # Установка Docker
    install_docker
    
    # Создание рабочей директории
    mkdir -p "$WORKDIR"
    mkdir -p "$BACKUP_DIR"
    
    # Создание .env файла
    if [ ! -f "$ENV_FILE" ]; then
        cat > "$ENV_FILE" <<EOF
# === Mawari Node Configuration ===
MNTESTNET_IMAGE=${DEFAULT_IMAGE}
OWNER_ADDRESS=
EOF
        print_success "Создан конфигурационный файл"
    fi
    
    # Загрузка переменных
    source "$ENV_FILE"
    
    # Запрос адреса кошелька
    if [ -z "$OWNER_ADDRESS" ]; then
        echo ""
        print_info "Введите адрес кошелька Ethereum (0x...)"
        echo -ne "${YELLOW}Адрес: ${NC}"
        read OWNER_ADDRESS
        
        # Валидация адреса
        if [[ ! "$OWNER_ADDRESS" =~ ^0x[0-9a-fA-F]{40}$ ]]; then
            print_error "Неверный формат адреса. Ожидается 0x + 40 hex-символов"
            log "ERROR: Invalid address format: $OWNER_ADDRESS"
            return 1
        fi
        
        sed -i "s|^OWNER_ADDRESS=.*|OWNER_ADDRESS=${OWNER_ADDRESS}|g" "$ENV_FILE"
        print_success "Адрес сохранён"
    fi
    
    # Установка образа
    if [ -z "$MNTESTNET_IMAGE" ]; then
        MNTESTNET_IMAGE="$DEFAULT_IMAGE"
        sed -i "s|^MNTESTNET_IMAGE=.*|MNTESTNET_IMAGE=${MNTESTNET_IMAGE}|g" "$ENV_FILE"
    fi
    
    # Запуск контейнера
    print_info "Скачивание образа Mawari Node..."
    docker pull "$MNTESTNET_IMAGE"
    
    # Удаление старого контейнера если существует
    if [ "$(docker ps -aq -f name=^${CONTAINER_NAME}$)" ]; then
        print_info "Удаление старого контейнера..."
        docker stop "$CONTAINER_NAME" >/dev/null 2>&1 || true
        docker rm "$CONTAINER_NAME" >/dev/null 2>&1 || true
    fi
    
    print_info "Запуск Mawari Node..."
    docker run -d \
        --name "$CONTAINER_NAME" \
        --pull always \
        --restart unless-stopped \
        -v "$WORKDIR:/app/cache" \
        -e OWNERS_ALLOWLIST="$OWNER_ADDRESS" \
        "$MNTESTNET_IMAGE"
    
    # Проверка запуска
    sleep 3
    if docker ps | grep -q "$CONTAINER_NAME"; then
        print_success "Нода успешно запущена!"
        log "Node started successfully"
        echo ""
        print_info "Проверка логов через 5 секунд..."
        sleep 5
        docker logs --tail 30 "$CONTAINER_NAME"
    else
        print_error "Ошибка запуска контейнера"
        docker logs "$CONTAINER_NAME"
        log "ERROR: Container failed to start"
        return 1
    fi
    
    echo ""
    echo -e "${PURPLE}═══════════════════════════════════════════${NC}"
    print_success "Установка завершена!"
    echo -e "${CYAN}Адрес кошелька: ${OWNER_ADDRESS}${NC}"
    echo -e "${CYAN}Директория: ${WORKDIR}${NC}"
    echo -e "${PURPLE}═══════════════════════════════════════════${NC}"
    echo ""
    echo -e "${GREEN}CRYPTO FORTOCHKA — вся крипта в одном месте!${NC}"
    echo -e "${CYAN}Telegram: https://t.me/cryptoforto${NC}"
}

# Обновление ноды
update_node() {
    print_header
    
    if [ ! -f "$ENV_FILE" ]; then
        print_error "Нода не установлена!"
        return 1
    fi
    
    # Создание backup перед обновлением
    print_info "Создание backup перед обновлением..."
    create_backup
    
    # Загрузка конфигурации
    source "$ENV_FILE"
    
    print_info "Обновление Mawari Node..."
    docker pull "$MNTESTNET_IMAGE"
    
    print_info "Перезапуск контейнера..."
    docker stop "$CONTAINER_NAME" >/dev/null 2>&1
    docker rm "$CONTAINER_NAME" >/dev/null 2>&1
    
    docker run -d \
        --name "$CONTAINER_NAME" \
        --pull always \
        --restart unless-stopped \
        -v "$WORKDIR:/app/cache" \
        -e OWNERS_ALLOWLIST="$OWNER_ADDRESS" \
        "$MNTESTNET_IMAGE"
    
    sleep 3
    if docker ps | grep -q "$CONTAINER_NAME"; then
        print_success "Нода обновлена и запущена!"
        log "Node updated successfully"
    else
        print_error "Ошибка при обновлении"
        log "ERROR: Update failed"
        return 1
    fi
    
    echo ""
    print_info "Логи контейнера:"
    docker logs --tail 30 "$CONTAINER_NAME"
}

# Показать статус
show_status() {
    print_header
    
    echo -e "${BLUE}═══ Статус контейнера ═══${NC}"
    echo ""
    docker ps -a --filter "name=$CONTAINER_NAME" --format "table {{.Names}}\t{{.Status}}\t{{.Image}}"
    echo ""
    
    if docker ps | grep -q "$CONTAINER_NAME"; then
        echo -e "${BLUE}═══ Использование ресурсов ═══${NC}"
        echo ""
        docker stats --no-stream "$CONTAINER_NAME" --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}"
        echo ""
        
        echo -e "${BLUE}═══ Информация о ноде ═══${NC}"
        if [ -f "$ENV_FILE" ]; then
            source "$ENV_FILE"
            echo -e "${CYAN}Адрес кошелька:${NC} $OWNER_ADDRESS"
            echo -e "${CYAN}Директория:${NC} $WORKDIR"
            echo -e "${CYAN}Образ:${NC} $MNTESTNET_IMAGE"
        fi
    else
        print_warning "Контейнер не запущен"
    fi
}

# Просмотр логов
view_logs() {
    if ! docker ps | grep -q "$CONTAINER_NAME"; then
        print_error "Контейнер не запущен"
        return 1
    fi
    
    print_info "Логи Mawari Node (Ctrl+C для выхода):"
    docker logs --tail 100 -f "$CONTAINER_NAME"
}

# Перезапуск ноды
restart_node() {
    print_info "Перезапуск Mawari Node..."
    docker restart "$CONTAINER_NAME"
    
    sleep 3
    if docker ps | grep -q "$CONTAINER_NAME"; then
        print_success "Нода перезапущена"
        log "Node restarted"
        echo ""
        docker logs --tail 20 "$CONTAINER_NAME"
    else
        print_error "Ошибка при перезапуске"
        log "ERROR: Restart failed"
    fi
}

# Удаление ноды
remove_node() {
    print_header
    
    print_warning "Это удалит контейнер Mawari Node"
    read -p "Вы уверены? (yes/no): " confirm
    
    if [ "$confirm" != "yes" ]; then
        print_info "Отменено"
        return 0
    fi
    
    print_info "Остановка контейнера..."
    docker stop "$CONTAINER_NAME" >/dev/null 2>&1 || true
    docker rm "$CONTAINER_NAME" >/dev/null 2>&1 || true
    print_success "Контейнер удалён"
    log "Container removed"
    
    echo ""
    read -p "Удалить данные и конфигурацию? (y/n): " remove_data
    if [[ "$remove_data" == "y" || "$remove_data" == "Y" ]]; then
        rm -rf "$WORKDIR"
        print_success "Все данные удалены"
        log "All data removed"
    else
        print_info "Данные сохранены в $WORKDIR"
        log "Data preserved in $WORKDIR"
    fi
    
    echo ""
    echo -e "${GREEN}CRYPTO FORTOCHKA — вся крипта в одном месте!${NC}"
    echo -e "${CYAN}Telegram: https://t.me/cryptoforto${NC}"
}

# Показать backup'ы
show_backups() {
    print_header
    
    echo -e "${BLUE}═══ Доступные Backup'ы ═══${NC}"
    echo ""
    
    if [ -d "$BACKUP_DIR" ] && [ "$(ls -A $BACKUP_DIR 2>/dev/null)" ]; then
        ls -lh "$BACKUP_DIR" | tail -n +2 | awk '{print $9, "-", $5, "-", $6, $7, $8}'
    else
        print_warning "Нет доступных backup'ов"
    fi
    
    echo ""
}

# Главное меню
main_menu() {
    while true; do
        print_header
        
        echo -e "${CYAN}📦 Установка и настройка:${NC}"
        echo -e "  1) Установить ноду"
        echo -e "  2) Проверить системные требования"
        echo ""
        echo -e "${CYAN}🚀 Управление:${NC}"
        echo -e "  3) Перезапустить ноду"
        echo -e "  4) Обновить ноду"
        echo ""
        echo -e "${CYAN}📊 Мониторинг:${NC}"
        echo -e "  5) Статус ноды"
        echo -e "  6) Просмотреть логи"
        echo ""
        echo -e "${CYAN}🔧 Обслуживание:${NC}"
        echo -e "  7) Показать backup'ы"
        echo -e "  8) Создать backup"
        echo -e "  9) Удалить ноду"
        echo ""
        echo -e "  0) Выход"
        echo ""
        echo -ne "${YELLOW}Ваш выбор: ${NC}"
        read choice
        
        case $choice in
            1)
                install_node
                read -p "Нажмите Enter для продолжения..."
                ;;
            2)
                print_header
                check_requirements
                read -p "Нажмите Enter для продолжения..."
                ;;
            3)
                restart_node
                read -p "Нажмите Enter для продолжения..."
                ;;
            4)
                update_node
                read -p "Нажмите Enter для продолжения..."
                ;;
            5)
                show_status
                read -p "Нажмите Enter для продолжения..."
                ;;
            6)
                view_logs
                ;;
            7)
                show_backups
                read -p "Нажмите Enter для продолжения..."
                ;;
            8)
                create_backup
                read -p "Нажмите Enter для продолжения..."
                ;;
            9)
                remove_node
                read -p "Нажмите Enter для продолжения..."
                ;;
            0)
                print_info "Выход..."
                log "Script exited by user"
                exit 0
                ;;
            *)
                print_error "Неверный выбор"
                sleep 2
                ;;
        esac
    done
}

# Создание рабочей директории для логов
mkdir -p "$WORKDIR"

# Запуск главного меню
log "Script started - version $SCRIPT_VERSION"
main_menu
