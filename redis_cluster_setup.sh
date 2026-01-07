#!/bin/bash

# رنگ‌ها برای خروجی
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# متغیرهای پیش‌فرض
REDIS_VERSION="7.2"
REDIS_PORT=6379
REDIS_CLUSTER_PORT=16379
REDIS_DIR="/opt/redis"
REDIS_DATA_DIR="/var/lib/redis"
REDIS_LOG_DIR="/var/log/redis"
REDIS_USER="redis"
CLUSTER_NODES=3
REDIS_PASSWORD=""
REDIS_BIND_IP="127.0.0.1"
ENABLE_FIREWALL=true

# تابع نمایش پیام
print_message() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

# بررسی دسترسی root
check_root() {
    if [ "$EUID" -ne 0 ]; then 
        print_error "لطفاً با دسترسی root اجرا کنید: sudo $0"
        exit 1
    fi
}

# بررسی نصب Redis
check_redis_installed() {
    # بررسی وجود redis-server
    if command -v redis-server &> /dev/null; then
        return 0
    fi
    
    # بررسی وجود در مسیر پیش‌فرض
    if [ -f "/usr/local/bin/redis-server" ]; then
        return 0
    fi
    
    # بررسی وجود سرویس systemd
    if systemctl list-unit-files | grep -q "redis"; then
        return 0
    fi
    
    # بررسی وجود فایل کانفیگ
    if [ -d "/etc/redis" ] && [ -n "$(ls -A /etc/redis/*.conf 2>/dev/null)" ]; then
        return 0
    fi
    
    return 1
}

# بررسی نصب وابستگی‌های ضروری
check_essential_dependencies() {
    local missing_deps=()
    
    if ! command -v wget &> /dev/null && ! command -v curl &> /dev/null; then
        missing_deps+=("wget یا curl")
    fi
    
    if ! command -v make &> /dev/null; then
        missing_deps+=("make")
    fi
    
    if ! command -v gcc &> /dev/null; then
        missing_deps+=("gcc")
    fi
    
    if [ ${#missing_deps[@]} -gt 0 ]; then
        return 1
    fi
    
    return 0
}

# نصب وابستگی‌ها
install_dependencies() {
    print_message "در حال نصب وابستگی‌ها..."
    
    if [ -f /etc/debian_version ]; then
        apt-get update
        apt-get install -y build-essential tcl wget curl gcc make
    elif [ -f /etc/redhat-release ]; then
        yum groupinstall -y "Development Tools"
        yum install -y tcl wget curl gcc make
    else
        print_error "سیستم عامل پشتیبانی نشده"
        exit 1
    fi
}

# نصب Redis از package manager (راه حل جایگزین)
install_redis_from_package() {
    print_message "در حال نصب Redis از package manager..."
    
    if [ -f /etc/debian_version ]; then
        # برای Debian/Ubuntu
        apt-get update
        apt-get install -y redis-server redis-tools
        if [ $? -eq 0 ]; then
            print_message "Redis از package manager با موفقیت نصب شد"
            return 0
        fi
    elif [ -f /etc/redhat-release ]; then
        # برای CentOS/RHEL
        if command -v dnf &> /dev/null; then
            dnf install -y redis
        else
            yum install -y epel-release
            yum install -y redis
        fi
        if [ $? -eq 0 ]; then
            print_message "Redis از package manager با موفقیت نصب شد"
            return 0
        fi
    fi
    
    return 1
}

# ایجاد کاربر Redis
create_redis_user() {
    if id "$REDIS_USER" &>/dev/null; then
        print_message "کاربر $REDIS_USER از قبل وجود دارد"
    else
        print_message "در حال ایجاد کاربر $REDIS_USER..."
        useradd -r -s /bin/false $REDIS_USER
    fi
}

# دانلود و کامپایل Redis
install_redis() {
    print_message "در حال دانلود و نصب Redis..."
    
    cd /tmp
    if [ -d "redis-$REDIS_VERSION" ]; then
        rm -rf "redis-$REDIS_VERSION"
    fi
    
    # لیست URL های ممکن برای دانلود
    REDIS_URLS=(
        "https://download.redis.io/releases/redis-$REDIS_VERSION.tar.gz"
        "https://download.redis.io/releases/redis-${REDIS_VERSION}.0.tar.gz"
        "https://download.redis.io/releases/redis-${REDIS_VERSION}.1.tar.gz"
        "https://download.redis.io/releases/redis-${REDIS_VERSION}.2.tar.gz"
        "https://download.redis.io/releases/redis-${REDIS_VERSION}.3.tar.gz"
        "https://download.redis.io/releases/redis-7.0.15.tar.gz"
        "https://download.redis.io/releases/redis-7.2.5.tar.gz"
    )
    
    DOWNLOAD_SUCCESS=false
    DOWNLOADED_FILE=""
    
    # امتحان دانلود از URL های مختلف
    for url in "${REDIS_URLS[@]}"; do
        print_message "در حال امتحان دانلود از: $url"
        
        # استفاده از wget یا curl
        if command -v wget &> /dev/null; then
            wget --timeout=30 --tries=3 -q --show-progress "$url" 2>&1
            WGET_EXIT=$?
            if [ $WGET_EXIT -eq 0 ]; then
                DOWNLOADED_FILE=$(basename "$url")
                DOWNLOAD_SUCCESS=true
                break
            else
                print_warning "دانلود از $url ناموفق بود (کد خروج: $WGET_EXIT)"
            fi
        elif command -v curl &> /dev/null; then
            curl -L --connect-timeout 30 --max-time 300 -f -o "$(basename "$url")" "$url" 2>&1
            CURL_EXIT=$?
            if [ $CURL_EXIT -eq 0 ]; then
                DOWNLOADED_FILE=$(basename "$url")
                DOWNLOAD_SUCCESS=true
                break
            else
                print_warning "دانلود از $url ناموفق بود (کد خروج: $CURL_EXIT)"
            fi
        else
            print_error "هیچ ابزار دانلودی (wget یا curl) یافت نشد"
            exit 1
        fi
    done
    
    if [ "$DOWNLOAD_SUCCESS" = false ]; then
        print_error "خطا در دانلود Redis از تمام URL های امتحان شده"
        print_warning "لطفاً اتصال اینترنت و دسترسی به download.redis.io را بررسی کنید"
        print_message "در حال امتحان نصب از package manager..."
        
        if install_redis_from_package; then
            print_message "Redis از package manager نصب شد. ادامه با این نسخه..."
            return 0
        else
            print_error "نصب از package manager نیز ناموفق بود"
            print_message "می‌توانید به صورت دستی Redis را دانلود کنید:"
            print_message "  cd /tmp"
            print_message "  wget https://download.redis.io/releases/redis-7.2.5.tar.gz"
            print_message "  tar xzf redis-7.2.5.tar.gz"
            print_message "  cd redis-7.2.5"
            print_message "  make && make install"
            exit 1
        fi
    fi
    
    if [ ! -f "$DOWNLOADED_FILE" ]; then
        print_error "فایل دانلود شده یافت نشد: $DOWNLOADED_FILE"
        exit 1
    fi
    
    print_message "فایل $DOWNLOADED_FILE با موفقیت دانلود شد"
    
    # استخراج نام دایرکتوری از فایل
    EXTRACT_DIR=$(tar -tzf "$DOWNLOADED_FILE" | head -1 | cut -f1 -d"/")
    
    print_message "در حال استخراج فایل..."
    tar xzf "$DOWNLOADED_FILE"
    if [ $? -ne 0 ]; then
        print_error "خطا در استخراج فایل"
        exit 1
    fi
    
    if [ ! -d "$EXTRACT_DIR" ]; then
        print_error "دایرکتوری استخراج شده یافت نشد: $EXTRACT_DIR"
        exit 1
    fi
    
    cd "$EXTRACT_DIR"
    
    print_message "در حال کامپایل Redis..."
    make
    if [ $? -ne 0 ]; then
        print_error "خطا در کامپایل Redis"
        print_message "لطفاً لاگ کامپایل را بررسی کنید"
        exit 1
    fi
    
    print_message "در حال نصب Redis..."
    make install
    if [ $? -ne 0 ]; then
        print_error "خطا در نصب Redis"
        exit 1
    fi
    
    cd /
    rm -rf /tmp/redis-*.tar.gz /tmp/redis-*
    
    print_message "Redis با موفقیت نصب شد"
}

# ایجاد دایرکتوری‌ها
create_directories() {
    print_message "در حال ایجاد دایرکتوری‌ها..."
    
    mkdir -p $REDIS_DIR
    mkdir -p $REDIS_DATA_DIR
    mkdir -p $REDIS_LOG_DIR
    mkdir -p /etc/redis
    
    chown -R $REDIS_USER:$REDIS_USER $REDIS_DIR
    chown -R $REDIS_USER:$REDIS_USER $REDIS_DATA_DIR
    chown -R $REDIS_USER:$REDIS_USER $REDIS_LOG_DIR
    chmod 700 $REDIS_DATA_DIR
    chmod 750 $REDIS_LOG_DIR
}

# تولید رمز عبور امن
generate_password() {
    openssl rand -base64 32 | tr -d "=+/" | cut -c1-25
}

# درخواست تنظیمات امنیتی
get_security_settings() {
    print_message "=== تنظیمات امنیتی ==="
    
    read -p "آیا می‌خواهید رمز عبور برای Redis تنظیم کنید؟ (y/n) [پیشنهاد: y]: " use_password
    use_password=${use_password:-y}
    
    if [ "$use_password" = "y" ] || [ "$use_password" = "Y" ]; then
        read -sp "رمز عبور Redis را وارد کنید (یا Enter برای تولید خودکار): " user_password
        echo ""
        
        if [ -z "$user_password" ]; then
            REDIS_PASSWORD=$(generate_password)
            print_message "رمز عبور خودکار تولید شد: $REDIS_PASSWORD"
            print_warning "لطفاً این رمز عبور را در جای امنی ذخیره کنید!"
        else
            if [ ${#user_password} -lt 8 ]; then
                print_warning "رمز عبور باید حداقل 8 کاراکتر باشد. رمز عبور خودکار تولید می‌شود."
                REDIS_PASSWORD=$(generate_password)
                print_message "رمز عبور تولید شده: $REDIS_PASSWORD"
            else
                REDIS_PASSWORD=$user_password
            fi
        fi
    else
        print_warning "هشدار: Redis بدون رمز عبور اجرا می‌شود (غیر امن برای production)"
    fi
    
    read -p "IP های مجاز برای اتصال را وارد کنید (مثلاً: 127.0.0.1,192.168.1.0/24) [پیش‌فرض: 127.0.0.1]: " bind_ips
    REDIS_BIND_IP=${bind_ips:-127.0.0.1}
    
    read -p "آیا می‌خواهید فایروال تنظیم شود؟ (y/n) [پیشنهاد: y]: " setup_fw
    ENABLE_FIREWALL=${setup_fw:-y}
}

# تنظیم فایروال
configure_firewall() {
    if [ "$ENABLE_FIREWALL" != "y" ] && [ "$ENABLE_FIREWALL" != "Y" ]; then
        return 0
    fi
    
    print_message "در حال تنظیم فایروال..."
    
    if command -v ufw &> /dev/null; then
        # Ubuntu/Debian با UFW
        ufw allow $REDIS_PORT/tcp comment "Redis"
        ufw allow $REDIS_CLUSTER_PORT/tcp comment "Redis Cluster"
        print_message "قوانین فایروال UFW اضافه شد"
    elif command -v firewall-cmd &> /dev/null; then
        # CentOS/RHEL با firewalld
        firewall-cmd --permanent --add-port=$REDIS_PORT/tcp
        firewall-cmd --permanent --add-port=$REDIS_CLUSTER_PORT/tcp
        firewall-cmd --reload
        print_message "قوانین فایروال firewalld اضافه شد"
    elif command -v iptables &> /dev/null; then
        # iptables
        iptables -A INPUT -p tcp --dport $REDIS_PORT -j ACCEPT
        iptables -A INPUT -p tcp --dport $REDIS_CLUSTER_PORT -j ACCEPT
        print_message "قوانین فایروال iptables اضافه شد"
        print_warning "لطفاً قوانین iptables را ذخیره کنید: iptables-save > /etc/iptables/rules.v4"
    else
        print_warning "هیچ فایروالی یافت نشد. لطفاً به صورت دستی تنظیم کنید."
    fi
}

# کانفیگ Redis برای Master
configure_redis_master() {
    local node_id=$1
    local port=$2
    local cluster_port=$3
    
    print_message "در حال کانفیگ Redis Master برای node $node_id..."
    
    # ساخت فایل کانفیگ
    cat > /etc/redis/redis-$node_id.conf <<EOF
# Redis Configuration for Master Node $node_id
port $port
bind $REDIS_BIND_IP

# Security Settings
EOF

    # افزودن رمز عبور اگر تنظیم شده باشد
    if [ -n "$REDIS_PASSWORD" ]; then
        cat >> /etc/redis/redis-$node_id.conf <<EOF
requirepass $REDIS_PASSWORD
masterauth $REDIS_PASSWORD
protected-mode yes
EOF
    else
        cat >> /etc/redis/redis-$node_id.conf <<EOF
protected-mode no
EOF
        print_warning "هشدار: protected-mode غیرفعال است - فقط برای محیط تست!"
    fi

    # تولید نام تصادفی برای CONFIG
    CONFIG_RENAME="CONFIG_$(openssl rand -hex 6 2>/dev/null || echo $(date +%s))"
    
    cat >> /etc/redis/redis-$node_id.conf <<EOF

# Cluster Configuration
cluster-enabled yes
cluster-config-file nodes-$node_id.conf
cluster-node-timeout 15000
cluster-require-full-coverage yes

# Data Directory
dir $REDIS_DATA_DIR/node-$node_id
dbfilename dump-$node_id.rdb

# Logging
logfile $REDIS_LOG_DIR/redis-$node_id.log
loglevel notice

# Persistence
save 900 1
save 300 10
save 60 10000

# Memory
maxmemory-policy allkeys-lru

# Network
tcp-backlog 511
timeout 0
tcp-keepalive 300

# Security - Disable dangerous commands
rename-command FLUSHDB ""
rename-command FLUSHALL ""
rename-command CONFIG "$CONFIG_RENAME"
rename-command EVAL ""
rename-command DEBUG ""

# ACL (Access Control List) - محدود کردن دسترسی
# user default on >$REDIS_PASSWORD ~* &* +@all
EOF

    mkdir -p $REDIS_DATA_DIR/node-$node_id
    chown -R $REDIS_USER:$REDIS_USER $REDIS_DATA_DIR/node-$node_id
    
    # تنظیم مالکیت و دسترسی فایل کانفیگ (redis باید بتواند بخواند)
    chown $REDIS_USER:$REDIS_USER /etc/redis/redis-$node_id.conf
    chmod 640 /etc/redis/redis-$node_id.conf
}

# کانفیگ Redis برای Replica
configure_redis_replica() {
    local node_id=$1
    local port=$2
    local master_ip=$3
    local master_port=$4
    
    print_message "در حال کانفیگ Redis Replica برای node $node_id..."
    
    cat > /etc/redis/redis-$node_id.conf <<EOF
# Redis Configuration for Replica Node $node_id
port $port
bind $REDIS_BIND_IP

# Security Settings
EOF

    # افزودن رمز عبور اگر تنظیم شده باشد
    if [ -n "$REDIS_PASSWORD" ]; then
        cat >> /etc/redis/redis-$node_id.conf <<EOF
requirepass $REDIS_PASSWORD
masterauth $REDIS_PASSWORD
protected-mode yes
EOF
    else
        cat >> /etc/redis/redis-$node_id.conf <<EOF
protected-mode no
EOF
        print_warning "هشدار: protected-mode غیرفعال است - فقط برای محیط تست!"
    fi

    # تولید نام تصادفی برای CONFIG
    CONFIG_RENAME="CONFIG_$(openssl rand -hex 6 2>/dev/null || echo $(date +%s))"
    
    cat >> /etc/redis/redis-$node_id.conf <<EOF

# Replication
replicaof $master_ip $master_port
replica-read-only yes

# Cluster Configuration
cluster-enabled yes
cluster-config-file nodes-$node_id.conf
cluster-node-timeout 15000
cluster-require-full-coverage yes

# Data Directory
dir $REDIS_DATA_DIR/node-$node_id
dbfilename dump-$node_id.rdb

# Logging
logfile $REDIS_LOG_DIR/redis-$node_id.log
loglevel notice

# Persistence
save 900 1
save 300 10
save 60 10000

# Memory
maxmemory-policy allkeys-lru

# Network
tcp-backlog 511
timeout 0
tcp-keepalive 300

# Security - Disable dangerous commands
rename-command FLUSHDB ""
rename-command FLUSHALL ""
rename-command CONFIG "$CONFIG_RENAME"
rename-command EVAL ""
rename-command DEBUG ""
EOF

    mkdir -p $REDIS_DATA_DIR/node-$node_id
    chown -R $REDIS_USER:$REDIS_USER $REDIS_DATA_DIR/node-$node_id
    
    # تنظیم مالکیت و دسترسی فایل کانفیگ (redis باید بتواند بخواند)
    chown $REDIS_USER:$REDIS_USER /etc/redis/redis-$node_id.conf
    chmod 640 /etc/redis/redis-$node_id.conf
}

# ایجاد Systemd Service
create_systemd_service() {
    local node_id=$1
    local port=$2
    
    print_message "در حال ایجاد systemd service برای node $node_id..."
    
    # ساخت دستور ExecStop با رمز عبور
    if [ -n "$REDIS_PASSWORD" ]; then
        EXEC_STOP="/usr/local/bin/redis-cli -a '$REDIS_PASSWORD' -p $port shutdown"
    else
        EXEC_STOP="/usr/local/bin/redis-cli -p $port shutdown"
    fi
    
    cat > /etc/systemd/system/redis-$node_id.service <<EOF
[Unit]
Description=Redis In-Memory Data Store (Node $node_id)
After=network.target

[Service]
User=$REDIS_USER
Group=$REDIS_USER
ExecStart=/usr/local/bin/redis-server /etc/redis/redis-$node_id.conf
ExecStop=$EXEC_STOP
Restart=always
RestartSec=3
LimitNOFILE=65535
PrivateTmp=yes
ProtectSystem=strict
ReadWritePaths=$REDIS_DATA_DIR $REDIS_LOG_DIR

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable redis-$node_id.service
}

# راه‌اندازی Redis Cluster
setup_cluster() {
    local node_id=$1
    local port=$2
    
    print_message "در حال راه‌اندازی Redis node $node_id..."
    
    systemctl start redis-$node_id.service
    
    if systemctl is-active --quiet redis-$node_id.service; then
        print_message "Redis node $node_id با موفقیت راه‌اندازی شد"
    else
        print_error "خطا در راه‌اندازی Redis node $node_id"
        systemctl status redis-$node_id.service
        exit 1
    fi
}

# اتصال به Cluster موجود
join_cluster() {
    local new_node_ip=$1
    local new_node_port=$2
    local existing_node_ip=$3
    local existing_node_port=$4
    
    print_message "در حال اتصال به cluster موجود..."
    
    # راه‌اندازی node جدید
    setup_cluster "new" $new_node_port
    
    # اتصال به cluster
    sleep 3
    print_message "در حال افزودن node جدید به cluster..."
    
    # پیدا کردن مسیر redis-cli
    REDIS_CLI_PATH="/usr/local/bin/redis-cli"
    if [ ! -f "$REDIS_CLI_PATH" ]; then
        REDIS_CLI_PATH="redis-cli"
    fi
    
    if [ -n "$REDIS_PASSWORD" ]; then
        $REDIS_CLI_PATH -a "$REDIS_PASSWORD" --cluster add-node $new_node_ip:$new_node_port $existing_node_ip:$existing_node_port
    else
        $REDIS_CLI_PATH --cluster add-node $new_node_ip:$new_node_port $existing_node_ip:$existing_node_port
    fi
    
    if [ $? -eq 0 ]; then
        print_message "Node جدید با موفقیت به cluster اضافه شد!"
    else
        print_error "خطا در افزودن node به cluster"
        print_message "لطفاً بررسی کنید که:"
        print_message "  1. رمز عبور صحیح است"
        print_message "  2. IP و Port صحیح هستند"
        print_message "  3. فایروال اجازه اتصال می‌دهد"
    fi
}

# راه‌اندازی Master Node
setup_master_node() {
    print_message "=== راه‌اندازی Master Node ==="
    
    # دریافت تنظیمات امنیتی
    get_security_settings
    
    # تنظیم فایروال
    configure_firewall
    
    read -p "آیا می‌خواهید از حالت Cluster استفاده کنید؟ (y/n): " use_cluster
    
    if [ "$use_cluster" = "y" ] || [ "$use_cluster" = "Y" ]; then
        read -p "تعداد node های cluster را وارد کنید (حداقل 3): " CLUSTER_NODES
        
        if [ $CLUSTER_NODES -lt 3 ]; then
            print_warning "حداقل 3 node برای cluster لازم است. مقدار 3 تنظیم شد."
            CLUSTER_NODES=3
        fi
        
        print_message "در حال راه‌اندازی $CLUSTER_NODES node برای cluster..."
        
        # دریافت IP سرور
        SERVER_IP=$(hostname -I | awk '{print $1}')
        
        for i in $(seq 1 $CLUSTER_NODES); do
            port=$((REDIS_PORT + i - 1))
            configure_redis_master "node$i" $port $((REDIS_CLUSTER_PORT + i - 1))
            create_systemd_service "node$i" $port
            setup_cluster "node$i" $port
        done
        
        print_message "در حال ایجاد cluster..."
        sleep 3
        
        # ایجاد cluster با redis-cli
        CLUSTER_IPS=""
        for i in $(seq 1 $CLUSTER_NODES); do
            port=$((REDIS_PORT + i - 1))
            CLUSTER_IPS="$CLUSTER_IPS $SERVER_IP:$port"
        done
        
        # ایجاد cluster با رمز عبور
        if [ -n "$REDIS_PASSWORD" ]; then
            echo "yes" | redis-cli -a "$REDIS_PASSWORD" --cluster create $CLUSTER_IPS --cluster-replicas 0
            print_message "Cluster با موفقیت ایجاد شد!"
            print_message "برای اتصال: redis-cli -a '$REDIS_PASSWORD' -c -p $REDIS_PORT"
        else
            echo "yes" | redis-cli --cluster create $CLUSTER_IPS --cluster-replicas 0
            print_message "Cluster با موفقیت ایجاد شد!"
            print_message "برای اتصال: redis-cli -c -p $REDIS_PORT"
        fi
        
    else
        # حالت Master-Slave ساده
        print_message "در حال راه‌اندازی Master Node..."
        
        configure_redis_master "master" $REDIS_PORT $REDIS_CLUSTER_PORT
        create_systemd_service "master" $REDIS_PORT
        setup_cluster "master" $REDIS_PORT
        
        SERVER_IP=$(hostname -I | awk '{print $1}')
        print_message "Master Node با موفقیت راه‌اندازی شد!"
        print_message "IP سرور: $SERVER_IP"
        print_message "Port: $REDIS_PORT"
        if [ -n "$REDIS_PASSWORD" ]; then
            print_message "برای اتصال: redis-cli -a '$REDIS_PASSWORD' -p $REDIS_PORT"
        else
            print_message "برای اتصال: redis-cli -p $REDIS_PORT"
        fi
    fi
}

# راه‌اندازی Replica/Slave Node
setup_replica_node() {
    print_message "=== راه‌اندازی Replica/Slave Node ==="
    
    read -p "IP سرور Master را وارد کنید: " MASTER_IP
    read -p "Port سرور Master را وارد کنید (پیش‌فرض: 6379): " MASTER_PORT
    MASTER_PORT=${MASTER_PORT:-6379}
    
    # دریافت تنظیمات امنیتی از Master
    print_message "در حال دریافت تنظیمات امنیتی از Master..."
    read -p "آیا Master از رمز عبور استفاده می‌کند؟ (y/n): " master_has_password
    if [ "$master_has_password" = "y" ] || [ "$master_has_password" = "Y" ]; then
        read -sp "رمز عبور Master را وارد کنید: " REDIS_PASSWORD
        echo ""
        
        if [ -z "$REDIS_PASSWORD" ]; then
            print_error "رمز عبور نمی‌تواند خالی باشد"
            exit 1
        fi
    else
        REDIS_PASSWORD=""
    fi
    
    read -p "IP های مجاز برای اتصال را وارد کنید (مثلاً: 127.0.0.1,192.168.1.0/24) [پیش‌فرض: 0.0.0.0]: " bind_ips
    REDIS_BIND_IP=${bind_ips:-0.0.0.0}
    
    read -p "آیا می‌خواهید فایروال تنظیم شود؟ (y/n) [پیشنهاد: y]: " setup_fw
    ENABLE_FIREWALL=${setup_fw:-y}
    
    # تنظیم فایروال
    configure_firewall
    
    read -p "Port برای این Replica را وارد کنید (پیش‌فرض: 6380): " REPLICA_PORT
    REPLICA_PORT=${REPLICA_PORT:-6380}
    
    print_message "در حال راه‌اندازی Replica Node..."
    
    configure_redis_replica "replica" $REPLICA_PORT $MASTER_IP $MASTER_PORT
    create_systemd_service "replica" $REPLICA_PORT
    setup_cluster "replica" $REPLICA_PORT
    
    print_message "Replica Node با موفقیت راه‌اندازی شد!"
    print_message "متصل به Master: $MASTER_IP:$MASTER_PORT"
    print_message "Port این Replica: $REPLICA_PORT"
    if [ -n "$REDIS_PASSWORD" ]; then
        print_message "برای اتصال: redis-cli -a '$REDIS_PASSWORD' -p $REPLICA_PORT"
    else
        print_message "برای اتصال: redis-cli -p $REPLICA_PORT"
    fi
}

# دریافت تنظیمات امنیتی از cluster موجود
get_existing_cluster_security() {
    local node_ip=$1
    local node_port=$2
    
    print_message "=== دریافت تنظیمات امنیتی از cluster موجود ==="
    
    # پیدا کردن مسیر redis-cli
    REDIS_CLI_PATH="/usr/local/bin/redis-cli"
    if [ ! -f "$REDIS_CLI_PATH" ]; then
        REDIS_CLI_PATH="redis-cli"
    fi
    
    read -p "آیا cluster موجود از رمز عبور استفاده می‌کند؟ (y/n): " has_password
    if [ "$has_password" = "y" ] || [ "$has_password" = "Y" ]; then
        read -sp "رمز عبور cluster موجود را وارد کنید: " REDIS_PASSWORD
        echo ""
        
        if [ -z "$REDIS_PASSWORD" ]; then
            print_error "رمز عبور نمی‌تواند خالی باشد"
            exit 1
        fi
        
        # تست اتصال با رمز عبور
        print_message "در حال تست اتصال به cluster..."
        if $REDIS_CLI_PATH -a "$REDIS_PASSWORD" -h $node_ip -p $node_port ping > /dev/null 2>&1; then
            print_message "✓ اتصال به cluster موجود با موفقیت برقرار شد"
        else
            print_error "✗ نمی‌توان به cluster موجود متصل شد"
            print_message "لطفاً بررسی کنید:"
            print_message "  - رمز عبور صحیح است"
            print_message "  - IP و Port صحیح هستند"
            print_message "  - فایروال اجازه اتصال می‌دهد"
            exit 1
        fi
    else
        REDIS_PASSWORD=""
        # تست اتصال بدون رمز عبور
        print_message "در حال تست اتصال به cluster..."
        if $REDIS_CLI_PATH -h $node_ip -p $node_port ping > /dev/null 2>&1; then
            print_message "✓ اتصال به cluster موجود با موفقیت برقرار شد"
        else
            print_error "✗ نمی‌توان به cluster موجود متصل شد"
            print_message "لطفاً بررسی کنید:"
            print_message "  - IP و Port صحیح هستند"
            print_message "  - فایروال اجازه اتصال می‌دهد"
            print_warning "شاید cluster از رمز عبور استفاده می‌کند؟"
            exit 1
        fi
    fi
    
    read -p "IP های مجاز برای اتصال را وارد کنید (مثلاً: 127.0.0.1,192.168.1.0/24) [پیش‌فرض: 0.0.0.0 برای cluster]: " bind_ips
    REDIS_BIND_IP=${bind_ips:-0.0.0.0}
    
    if [ "$REDIS_BIND_IP" = "127.0.0.1" ]; then
        print_warning "هشدار: bind به 127.0.0.1 ممکن است باعث مشکل در ارتباط بین node های cluster شود"
        read -p "آیا می‌خواهید ادامه دهید؟ (y/n): " continue_bind
        if [ "$continue_bind" != "y" ] && [ "$continue_bind" != "Y" ]; then
            read -p "IP های مجاز را دوباره وارد کنید: " REDIS_BIND_IP
        fi
    fi
    
    read -p "آیا می‌خواهید فایروال تنظیم شود؟ (y/n) [پیشنهاد: y]: " setup_fw
    ENABLE_FIREWALL=${setup_fw:-y}
}

# افزودن Node جدید به Cluster
scale_cluster() {
    print_message "=== افزودن Node جدید به Cluster ==="
    
    read -p "IP یکی از node های موجود cluster را وارد کنید: " EXISTING_NODE_IP
    read -p "Port node موجود را وارد کنید: " EXISTING_NODE_PORT
    
    # دریافت تنظیمات امنیتی از cluster موجود
    get_existing_cluster_security $EXISTING_NODE_IP $EXISTING_NODE_PORT
    
    # تنظیم فایروال
    configure_firewall
    
    SERVER_IP=$(hostname -I | awk '{print $1}')
    read -p "Port برای node جدید را وارد کنید (پیش‌فرض: 6380): " NEW_NODE_PORT
    NEW_NODE_PORT=${NEW_NODE_PORT:-6380}
    
    print_message "در حال افزودن node جدید به cluster..."
    print_message "تنظیمات امنیتی:"
    if [ -n "$REDIS_PASSWORD" ]; then
        print_message "  - رمز عبور: تنظیم شده ✓"
    else
        print_message "  - رمز عبور: تنظیم نشده ✗"
    fi
    print_message "  - IP های مجاز: $REDIS_BIND_IP"
    
    configure_redis_master "new" $NEW_NODE_PORT $((NEW_NODE_PORT + 10000))
    create_systemd_service "new" $NEW_NODE_PORT
    join_cluster $SERVER_IP $NEW_NODE_PORT $EXISTING_NODE_IP $EXISTING_NODE_PORT
    
    print_message "Node جدید با موفقیت به cluster اضافه شد!"
    if [ -n "$REDIS_PASSWORD" ]; then
        print_message "برای اتصال: redis-cli -a '$REDIS_PASSWORD' -c -p $NEW_NODE_PORT"
    else
        print_message "برای اتصال: redis-cli -c -p $NEW_NODE_PORT"
    fi
}

# افزودن IP مجاز به تمام node های cluster
add_allowed_ip() {
    print_message "=== افزودن IP مجاز به تمام node های cluster ==="
    
    read -p "IP یکی از node های موجود cluster را وارد کنید: " CLUSTER_NODE_IP
    read -p "Port node موجود را وارد کنید: " CLUSTER_NODE_PORT
    
    # پیدا کردن مسیر redis-cli
    REDIS_CLI_PATH="/usr/local/bin/redis-cli"
    if [ ! -f "$REDIS_CLI_PATH" ]; then
        REDIS_CLI_PATH="redis-cli"
    fi
    
    # بررسی رمز عبور
    read -p "آیا cluster از رمز عبور استفاده می‌کند؟ (y/n): " has_password
    CLUSTER_PASSWORD=""
    if [ "$has_password" = "y" ] || [ "$has_password" = "Y" ]; then
        read -sp "رمز عبور cluster را وارد کنید: " CLUSTER_PASSWORD
        echo ""
    fi
    
    # تست اتصال
    print_message "در حال اتصال به cluster..."
    if [ -n "$CLUSTER_PASSWORD" ]; then
        if ! $REDIS_CLI_PATH -a "$CLUSTER_PASSWORD" -h $CLUSTER_NODE_IP -p $CLUSTER_NODE_PORT ping > /dev/null 2>&1; then
            print_error "نمی‌توان به cluster متصل شد"
            return 1
        fi
    else
        if ! $REDIS_CLI_PATH -h $CLUSTER_NODE_IP -p $CLUSTER_NODE_PORT ping > /dev/null 2>&1; then
            print_error "نمی‌توان به cluster متصل شد"
            return 1
        fi
    fi
    
    print_message "✓ اتصال به cluster برقرار شد"
    
    # دریافت لیست node ها
    print_message "در حال دریافت لیست node های cluster..."
    if [ -n "$CLUSTER_PASSWORD" ]; then
        CLUSTER_NODES=$($REDIS_CLI_PATH -a "$CLUSTER_PASSWORD" -h $CLUSTER_NODE_IP -p $CLUSTER_NODE_PORT --cluster nodes 2>/dev/null)
    else
        CLUSTER_NODES=$($REDIS_CLI_PATH -h $CLUSTER_NODE_IP -p $CLUSTER_NODE_PORT --cluster nodes 2>/dev/null)
    fi
    
    if [ -z "$CLUSTER_NODES" ]; then
        print_error "نمی‌توان لیست node ها را دریافت کرد"
        return 1
    fi
    
    # دریافت IP جدید
    read -p "IP جدیدی که می‌خواهید اضافه کنید را وارد کنید: " NEW_IP
    
    if [ -z "$NEW_IP" ]; then
        print_error "IP نمی‌تواند خالی باشد"
        return 1
    fi
    
    # بررسی فرمت IP
    if ! echo "$NEW_IP" | grep -qE '^([0-9]{1,3}\.){3}[0-9]{1,3}(/[0-9]{1,2})?$'; then
        print_error "فرمت IP نامعتبر است"
        return 1
    fi
    
    print_message "در حال افزودن IP $NEW_IP به تمام node های cluster..."
    
    # پیدا کردن node های محلی (در همین سرور)
    LOCAL_IP=$(hostname -I | awk '{print $1}')
    ALL_LOCAL_IPS=$(hostname -I)
    LOCAL_NODES=()
    
    # بررسی فایل‌های کانفیگ محلی
    for conf_file in /etc/redis/redis-*.conf; do
        if [ ! -f "$conf_file" ]; then
            continue
        fi
        
        node_id=$(basename "$conf_file" | sed 's/redis-\(.*\)\.conf/\1/')
        port=$(grep "^port" "$conf_file" | awk '{print $2}')
        
        if [ -z "$port" ]; then
            continue
        fi
        
        # بررسی اینکه آیا این node در cluster است و در همین سرور است
        node_info=$(echo "$CLUSTER_NODES" | grep ":$port@" || echo "")
        if [ -n "$node_info" ]; then
            # استخراج IP از اطلاعات node
            node_ip=$(echo "$node_info" | awk '{print $2}' | cut -d: -f1)
            
            # بررسی اینکه آیا IP این node یکی از IP های محلی است
            if echo "$ALL_LOCAL_IPS" | grep -q "$node_ip"; then
                LOCAL_NODES+=("$node_id:$port")
                print_message "  ✓ Node $node_id (port $port) در همین سرور یافت شد"
            fi
        fi
    done
    
    if [ ${#LOCAL_NODES[@]} -eq 0 ]; then
        print_warning "هیچ node محلی در cluster یافت نشد"
        print_message "لطفاً در سروری که node های cluster در آن هستند این دستور را اجرا کنید"
        return 1
    fi
    
    print_message "تعداد node های محلی یافت شده: ${#LOCAL_NODES[@]}"
    
    # به‌روزرسانی فایل کانفیگ هر node
    SUCCESS_COUNT=0
    for node_info in "${LOCAL_NODES[@]}"; do
        node_id=$(echo "$node_info" | cut -d: -f1)
        port=$(echo "$node_info" | cut -d: -f2)
        conf_file="/etc/redis/redis-$node_id.conf"
        
        if [ ! -f "$conf_file" ]; then
            print_warning "فایل کانفیگ $conf_file یافت نشد"
            continue
        fi
        
        print_message "در حال به‌روزرسانی node $node_id (port $port)..."
        
        # خواندن IP های موجود (ممکن است چند IP با فاصله جدا شده باشند)
        bind_line=$(grep "^bind" "$conf_file")
        
        if [ -z "$bind_line" ]; then
            print_warning "  تنظیم bind در فایل کانفیگ یافت نشد"
            continue
        fi
        
        # استخراج تمام IP های موجود
        current_bind=$(echo "$bind_line" | sed 's/^bind //')
        
        # بررسی اینکه IP قبلاً اضافه شده یا نه
        if echo "$current_bind" | grep -qw "$NEW_IP"; then
            print_message "  IP $NEW_IP قبلاً در node $node_id اضافه شده است"
            continue
        fi
        
        # افزودن IP جدید به bind (با فاصله)
        new_bind="$current_bind $NEW_IP"
        
        # به‌روزرسانی فایل کانفیگ
        # استفاده از sed با pattern matching دقیق‌تر
        sed -i "s|^bind .*|bind $new_bind|" "$conf_file"
        
        if [ $? -eq 0 ]; then
            print_message "  ✓ IP $NEW_IP به node $node_id اضافه شد"
            
            # Restart سرویس
            if systemctl restart redis-$node_id.service > /dev/null 2>&1; then
                sleep 2
                if systemctl is-active --quiet redis-$node_id.service; then
                    print_message "  ✓ سرویس redis-$node_id با موفقیت restart شد"
                    SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
                else
                    print_error "  ✗ خطا در restart سرویس redis-$node_id"
                fi
            else
                print_error "  ✗ خطا در restart سرویس redis-$node_id"
            fi
        else
            print_error "  ✗ خطا در به‌روزرسانی فایل کانفیگ"
        fi
    done
    
    print_message ""
    print_message "=========================================="
    if [ $SUCCESS_COUNT -eq ${#LOCAL_NODES[@]} ]; then
        print_message "✓ IP $NEW_IP با موفقیت به تمام node های محلی اضافه شد"
        print_message "تعداد node های به‌روزرسانی شده: $SUCCESS_COUNT"
    else
        print_warning "برخی node ها به‌روزرسانی نشدند"
        print_message "تعداد موفق: $SUCCESS_COUNT از ${#LOCAL_NODES[@]}"
    fi
    
    # بررسی node های دیگر در سرورهای دیگر
    REMOTE_NODES=$(echo "$CLUSTER_NODES" | grep -v "$LOCAL_IP" | awk '{print $2}' | cut -d: -f1 | sort -u)
    if [ -n "$REMOTE_NODES" ]; then
        print_message ""
        print_warning "توجه: node های زیر در سرورهای دیگر هستند:"
        for remote_ip in $REMOTE_NODES; do
            echo "  - $remote_ip"
        done
        print_message "لطفاً به هر سرور بروید و همین دستور را اجرا کنید"
    fi
    
    print_message "=========================================="
}

# بررسی وضعیت Cluster
show_cluster_status() {
    print_message "=== بررسی وضعیت Cluster ==="
    
    # پیدا کردن node های محلی
    LOCAL_NODES=()
    LOCAL_IPS=$(hostname -I)
    
    # بررسی فایل‌های کانفیگ محلی
    for conf_file in /etc/redis/redis-*.conf; do
        if [ ! -f "$conf_file" ]; then
            continue
        fi
        
        node_id=$(basename "$conf_file" | sed 's/redis-\(.*\)\.conf/\1/')
        port=$(grep "^port" "$conf_file" | awk '{print $2}')
        
        if [ -n "$port" ]; then
            # بررسی اینکه آیا سرویس فعال است
            if systemctl is-active --quiet redis-$node_id.service 2>/dev/null; then
                LOCAL_NODES+=("$node_id:$port")
            fi
        fi
    done
    
    if [ ${#LOCAL_NODES[@]} -eq 0 ]; then
        print_warning "هیچ node فعالی در این سرور یافت نشد"
        read -p "برای بازگشت به منو Enter را فشار دهید..."
        return 1
    fi
    
    # استفاده از اولین node برای اتصال به cluster
    FIRST_NODE=$(echo "${LOCAL_NODES[0]}" | cut -d: -f2)
    FIRST_NODE_ID=$(echo "${LOCAL_NODES[0]}" | cut -d: -f1)
    FIRST_CONF="/etc/redis/redis-$FIRST_NODE_ID.conf"
    
    # خواندن IP و رمز عبور از کانفیگ
    NODE_IP=$(hostname -I | awk '{print $1}')
    CLUSTER_PASSWORD=""
    if grep -q "^requirepass" "$FIRST_CONF"; then
        CLUSTER_PASSWORD=$(grep "^requirepass" "$FIRST_CONF" | awk '{print $2}')
    fi
    
    # پیدا کردن مسیر redis-cli
    REDIS_CLI_PATH="/usr/local/bin/redis-cli"
    if [ ! -f "$REDIS_CLI_PATH" ]; then
        REDIS_CLI_PATH="redis-cli"
    fi
    
    # تست اتصال
    print_message "در حال اتصال به cluster..."
    if [ -n "$CLUSTER_PASSWORD" ]; then
        if ! $REDIS_CLI_PATH -a "$CLUSTER_PASSWORD" -h $NODE_IP -p $FIRST_NODE ping > /dev/null 2>&1; then
            print_error "نمی‌توان به cluster متصل شد"
            read -p "برای بازگشت به منو Enter را فشار دهید..."
            return 1
        fi
        CLUSTER_INFO=$($REDIS_CLI_PATH -a "$CLUSTER_PASSWORD" -h $NODE_IP -p $FIRST_NODE --cluster nodes 2>/dev/null)
        CLUSTER_SLOTS=$($REDIS_CLI_PATH -a "$CLUSTER_PASSWORD" -h $NODE_IP -p $FIRST_NODE cluster slots 2>/dev/null)
    else
        if ! $REDIS_CLI_PATH -h $NODE_IP -p $FIRST_NODE ping > /dev/null 2>&1; then
            print_error "نمی‌توان به cluster متصل شد"
            read -p "برای بازگشت به منو Enter را فشار دهید..."
            return 1
        fi
        CLUSTER_INFO=$($REDIS_CLI_PATH -h $NODE_IP -p $FIRST_NODE --cluster nodes 2>/dev/null)
        CLUSTER_SLOTS=$($REDIS_CLI_PATH -h $NODE_IP -p $FIRST_NODE cluster slots 2>/dev/null)
    fi
    
    if [ -z "$CLUSTER_INFO" ]; then
        print_warning "این سرور در حالت standalone است (cluster نیست)"
        
        # نمایش اطلاعات standalone
        echo ""
        echo -e "${BLUE}=== اطلاعات سرور محلی ===${NC}"
        echo "نوع: Standalone Redis"
        for node_info in "${LOCAL_NODES[@]}"; do
            node_id=$(echo "$node_info" | cut -d: -f1)
            port=$(echo "$node_info" | cut -d: -f2)
            conf_file="/etc/redis/redis-$node_id.conf"
            
            echo ""
            echo "Node: $node_id"
            echo "  Port: $port"
            echo "  وضعیت: $(systemctl is-active redis-$node_id.service 2>/dev/null || echo 'غیرفعال')"
            
            # IP های مجاز
            if grep -q "^bind" "$conf_file"; then
                bind_ips=$(grep "^bind" "$conf_file" | sed 's/^bind //')
                echo "  IP های مجاز: $bind_ips"
            fi
            
            # رمز عبور
            if grep -q "^requirepass" "$conf_file"; then
                echo "  رمز عبور: تنظیم شده ✓"
            else
                echo "  رمز عبور: تنظیم نشده ✗"
            fi
        done
        
        read -p "برای بازگشت به منو Enter را فشار دهید..."
        return 0
    fi
    
    print_message "✓ اتصال به cluster برقرار شد"
    echo ""
    
    # نمایش اطلاعات کلی cluster
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}   وضعیت Cluster${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
    
    # شمارش node ها
    TOTAL_NODES=$(echo "$CLUSTER_INFO" | wc -l)
    MASTER_NODES=$(echo "$CLUSTER_INFO" | grep -c "master" || echo "0")
    REPLICA_NODES=$(echo "$CLUSTER_INFO" | grep -c "slave" || echo "0")
    
    echo -e "${GREEN}اطلاعات کلی:${NC}"
    echo "  تعداد کل node ها: $TOTAL_NODES"
    echo "  تعداد Master node ها: $MASTER_NODES"
    echo "  تعداد Replica node ها: $REPLICA_NODES"
    echo ""
    
    # نمایش node های محلی
    echo -e "${GREEN}Node های این سرور:${NC}"
    LOCAL_IP=$(hostname -I | awk '{print $1}')
    
    for node_info in "${LOCAL_NODES[@]}"; do
        node_id=$(echo "$node_info" | cut -d: -f1)
        port=$(echo "$node_info" | cut -d: -f2)
        conf_file="/etc/redis/redis-$node_id.conf"
        
        # پیدا کردن اطلاعات node در cluster
        node_cluster_info=$(echo "$CLUSTER_INFO" | grep ":$port@" || echo "")
        
        echo ""
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo "Node ID: $node_id"
        echo "  Port: $port"
        echo "  IP: $LOCAL_IP"
        echo "  وضعیت سرویس: $(systemctl is-active redis-$node_id.service 2>/dev/null || echo 'غیرفعال')"
        
        # نوع node (master/replica)
        if [ -n "$node_cluster_info" ]; then
            node_role=$(echo "$node_cluster_info" | awk '{print $3}')
            node_master=$(echo "$node_cluster_info" | awk '{print $4}')
            
            if echo "$node_role" | grep -q "master"; then
                echo -e "  نقش: ${GREEN}Master${NC}"
                # نمایش slot های این master
                slots=$(echo "$CLUSTER_INFO" | grep ":$port@" | awk '{print $9}' | tr ',' ' ')
                if [ -n "$slots" ]; then
                    echo "  Slot Range: $slots"
                fi
            elif echo "$node_role" | grep -q "slave"; then
                echo -e "  نقش: ${YELLOW}Replica${NC}"
                if [ "$node_master" != "-" ]; then
                    master_info=$(echo "$CLUSTER_INFO" | grep "$node_master" | head -1)
                    master_ip=$(echo "$master_info" | awk '{print $2}' | cut -d: -f1)
                    master_port=$(echo "$master_info" | awk '{print $2}' | cut -d: -f2 | cut -d@ -f1)
                    echo "  Master: $master_ip:$master_port"
                fi
            fi
        else
            echo -e "  نقش: ${YELLOW}در حال اتصال به cluster...${NC}"
        fi
        
        # IP های مجاز
        if grep -q "^bind" "$conf_file"; then
            bind_ips=$(grep "^bind" "$conf_file" | sed 's/^bind //')
            echo "  IP های مجاز: $bind_ips"
        fi
        
        # رمز عبور
        if grep -q "^requirepass" "$conf_file"; then
            echo "  رمز عبور: تنظیم شده ✓"
        else
            echo -e "  رمز عبور: ${RED}تنظیم نشده ✗${NC}"
        fi
    done
    
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    
    # نمایش تمام node های cluster
    echo ""
    echo -e "${GREEN}تمام Node های Cluster:${NC}"
    echo ""
    
    while IFS= read -r line; do
        if [ -z "$line" ]; then
            continue
        fi
        
        node_id=$(echo "$line" | awk '{print $1}')
        node_addr=$(echo "$line" | awk '{print $2}')
        node_ip=$(echo "$node_addr" | cut -d: -f1)
        node_port=$(echo "$node_addr" | cut -d: -f2 | cut -d@ -f1)
        node_role=$(echo "$line" | awk '{print $3}')
        node_master=$(echo "$line" | awk '{print $4}')
        node_status=$(echo "$line" | awk '{print $7}')
        
        # تعیین رنگ بر اساس نقش
        if echo "$node_role" | grep -q "master"; then
            ROLE_COLOR=$GREEN
            ROLE_TEXT="Master"
        elif echo "$node_role" | grep -q "slave"; then
            ROLE_COLOR=$YELLOW
            ROLE_TEXT="Replica"
        else
            ROLE_COLOR=$RED
            ROLE_TEXT="Unknown"
        fi
        
        # تعیین رنگ بر اساس وضعیت
        if [ "$node_status" = "connected" ]; then
            STATUS_COLOR=$GREEN
            STATUS_TEXT="✓ متصل"
        else
            STATUS_COLOR=$RED
            STATUS_TEXT="✗ قطع"
        fi
        
        # بررسی اینکه آیا این node در همین سرور است
        if echo "$LOCAL_IPS" | grep -q "$node_ip"; then
            SERVER_MARK="${BLUE}[این سرور]${NC}"
        else
            SERVER_MARK=""
        fi
        
        echo -e "  $node_ip:$node_port - ${ROLE_COLOR}$ROLE_TEXT${NC} - ${STATUS_COLOR}$STATUS_TEXT${NC} $SERVER_MARK"
        
        if echo "$node_role" | grep -q "slave" && [ "$node_master" != "-" ]; then
            master_info=$(echo "$CLUSTER_INFO" | grep "$node_master" | head -1)
            if [ -n "$master_info" ]; then
                master_addr=$(echo "$master_info" | awk '{print $2}')
                echo -e "    └─ Master: $master_addr"
            fi
        fi
    done <<< "$CLUSTER_INFO"
    
    echo ""
    echo -e "${BLUE}========================================${NC}"
    
    read -p "برای بازگشت به منو Enter را فشار دهید..."
}

# رفع خودکار مشکلات
auto_fix_issues() {
    local issue_type=$1
    local issue_data=$2
    
    case "$issue_type" in
        "missing_user")
            print_message "  در حال ایجاد کاربر Redis..."
            create_redis_user
            return $?
            ;;
        "missing_dirs")
            print_message "  در حال ایجاد دایرکتوری‌ها..."
            create_directories
            return $?
            ;;
        "service_inactive")
            local service_name=$issue_data
            print_message "  در حال راه‌اندازی سرویس $service_name..."
            systemctl start "$service_name" 2>/dev/null
            sleep 2
            if systemctl is-active --quiet "$service_name"; then
                return 0
            else
                # بررسی دلیل خطا
                systemctl status "$service_name" --no-pager -l | head -20
                return 1
            fi
            ;;
        "service_failed")
            local service_name=$issue_data
            print_message "  در حال reset کردن سرویس $service_name..."
            systemctl reset-failed "$service_name" 2>/dev/null
            systemctl start "$service_name" 2>/dev/null
            sleep 2
            if systemctl is-active --quiet "$service_name"; then
                return 0
            else
                return 1
            fi
            ;;
        "wrong_permissions")
            local file_path=$issue_data
            print_message "  در حال اصلاح دسترسی فایل $file_path..."
            chown $REDIS_USER:$REDIS_USER "$file_path" 2>/dev/null
            chmod 640 "$file_path" 2>/dev/null
            return $?
            ;;
        "config_permission_denied")
            local conf_file=$issue_data
            print_message "  در حال اصلاح دسترسی فایل کانفیگ $conf_file..."
            chown $REDIS_USER:$REDIS_USER "$conf_file" 2>/dev/null
            chmod 640 "$conf_file" 2>/dev/null
            # همچنین بررسی دسترسی دایرکتوری
            chown $REDIS_USER:$REDIS_USER /etc/redis 2>/dev/null
            chmod 755 /etc/redis 2>/dev/null
            return $?
            ;;
        "missing_bind")
            local conf_file=$issue_data
            print_message "  در حال افزودن تنظیم bind به $conf_file..."
            # افزودن bind پیش‌فرض
            if ! grep -q "^bind" "$conf_file"; then
                sed -i "/^port/a bind 127.0.0.1" "$conf_file"
                return $?
            fi
            return 0
            ;;
        "missing_password")
            local conf_file=$issue_data
            print_warning "  ⚠ افزودن رمز عبور نیاز به تایید کاربر دارد"
            read -p "  آیا می‌خواهید رمز عبور اضافه کنید؟ (y/n): " add_pass
            if [ "$add_pass" = "y" ] || [ "$add_pass" = "Y" ]; then
                read -sp "  رمز عبور را وارد کنید (یا Enter برای تولید خودکار): " user_pass
                echo ""
                if [ -z "$user_pass" ]; then
                    user_pass=$(generate_password)
                fi
                # افزودن requirepass و masterauth
                if ! grep -q "^requirepass" "$conf_file"; then
                    sed -i "/^protected-mode/a requirepass $user_pass" "$conf_file"
                fi
                if ! grep -q "^masterauth" "$conf_file"; then
                    sed -i "/^requirepass/a masterauth $user_pass" "$conf_file"
                fi
                # فعال کردن protected-mode
                sed -i 's/^protected-mode no/protected-mode yes/' "$conf_file"
                if ! grep -q "^protected-mode" "$conf_file"; then
                    sed -i "/^masterauth/a protected-mode yes" "$conf_file"
                fi
                print_message "  ✓ رمز عبور اضافه شد"
                return 0
            fi
            return 1
            ;;
        "cluster_disabled")
            local conf_file=$issue_data
            print_message "  در حال فعال کردن cluster..."
            if ! grep -q "^cluster-enabled" "$conf_file"; then
                sed -i "/^port/a cluster-enabled yes" "$conf_file"
            else
                sed -i 's/^cluster-enabled no/cluster-enabled yes/' "$conf_file"
            fi
            return $?
            ;;
        "firewall_rules")
            print_message "  در حال افزودن قوانین فایروال..."
            configure_firewall
            return $?
            ;;
        *)
            return 1
            ;;
    esac
}

# عیب‌یابی و رفع خودکار Cluster
diagnose_cluster() {
    print_message "=== عیب‌یابی و رفع خودکار Cluster ==="
    echo ""
    
    local issues_found=0
    local warnings_found=0
    local fixed_issues=0
    local failed_fixes=0
    
    # پیدا کردن مسیر redis-cli
    REDIS_CLI_PATH="/usr/local/bin/redis-cli"
    if [ ! -f "$REDIS_CLI_PATH" ]; then
        REDIS_CLI_PATH="redis-cli"
    fi
    
    # 1. بررسی نصب Redis
    echo -e "${BLUE}[1] بررسی نصب Redis${NC}"
    if ! command -v redis-server &> /dev/null && [ ! -f "/usr/local/bin/redis-server" ]; then
        print_error "  ✗ Redis نصب نشده است"
        issues_found=$((issues_found + 1))
    else
        REDIS_VERSION=$(redis-server --version 2>/dev/null | awk '{print $3}' || echo "نامشخص")
        print_message "  ✓ Redis نصب شده است (نسخه: $REDIS_VERSION)"
    fi
    echo ""
    
    # 2. بررسی وجود redis-cli
    echo -e "${BLUE}[2] بررسی redis-cli${NC}"
    if ! command -v $REDIS_CLI_PATH &> /dev/null && [ ! -f "/usr/local/bin/redis-cli" ]; then
        print_error "  ✗ redis-cli یافت نشد"
        issues_found=$((issues_found + 1))
    else
        print_message "  ✓ redis-cli موجود است"
    fi
    echo ""
    
    # 3. بررسی کاربر Redis
    echo -e "${BLUE}[3] بررسی کاربر Redis${NC}"
    if ! id "$REDIS_USER" &>/dev/null; then
        print_error "  ✗ کاربر $REDIS_USER وجود ندارد"
        issues_found=$((issues_found + 1))
        if auto_fix_issues "missing_user" ""; then
            print_message "  ✓ کاربر Redis ایجاد شد"
            fixed_issues=$((fixed_issues + 1))
        else
            failed_fixes=$((failed_fixes + 1))
        fi
    else
        print_message "  ✓ کاربر $REDIS_USER موجود است"
    fi
    echo ""
    
    # 4. بررسی دایرکتوری‌ها
    echo -e "${BLUE}[4] بررسی دایرکتوری‌ها${NC}"
    local missing_dirs=0
    for dir in "$REDIS_DATA_DIR" "$REDIS_LOG_DIR" "/etc/redis"; do
        if [ ! -d "$dir" ]; then
            print_warning "  ⚠ دایرکتوری $dir وجود ندارد"
            warnings_found=$((warnings_found + 1))
            missing_dirs=1
        else
            print_message "  ✓ دایرکتوری $dir موجود است"
        fi
    done
    if [ $missing_dirs -eq 1 ]; then
        if auto_fix_issues "missing_dirs" ""; then
            print_message "  ✓ دایرکتوری‌ها ایجاد شدند"
            fixed_issues=$((fixed_issues + 1))
        else
            failed_fixes=$((failed_fixes + 1))
        fi
    fi
    echo ""
    
    # 5. بررسی فایل‌های کانفیگ
    echo -e "${BLUE}[5] بررسی فایل‌های کانفیگ${NC}"
    CONFIG_FILES=$(ls /etc/redis/redis-*.conf 2>/dev/null)
    if [ -z "$CONFIG_FILES" ]; then
        print_warning "  ⚠ هیچ فایل کانفیگی یافت نشد"
        warnings_found=$((warnings_found + 1))
    else
        CONFIG_COUNT=$(echo "$CONFIG_FILES" | wc -l)
        print_message "  ✓ $CONFIG_COUNT فایل کانفیگ یافت شد"
        
        # بررسی محتوای فایل‌های کانفیگ
        for conf_file in $CONFIG_FILES; do
            node_id=$(basename "$conf_file" | sed 's/redis-\(.*\)\.conf/\1/')
            
            # بررسی bind
            if ! grep -q "^bind" "$conf_file"; then
                print_warning "    ⚠ فایل $node_id: تنظیم bind یافت نشد"
                warnings_found=$((warnings_found + 1))
                if auto_fix_issues "missing_bind" "$conf_file"; then
                    print_message "    ✓ تنظیم bind اضافه شد"
                    fixed_issues=$((fixed_issues + 1))
                else
                    failed_fixes=$((failed_fixes + 1))
                fi
            fi
            
            # بررسی رمز عبور
            if ! grep -q "^requirepass" "$conf_file"; then
                print_warning "    ⚠ فایل $node_id: رمز عبور تنظیم نشده (غیر امن)"
                warnings_found=$((warnings_found + 1))
                if auto_fix_issues "missing_password" "$conf_file"; then
                    # نیاز به restart سرویس
                    if systemctl is-active --quiet redis-$node_id.service 2>/dev/null; then
                        print_message "    در حال restart سرویس..."
                        systemctl restart redis-$node_id.service
                        sleep 2
                    fi
                fi
            fi
            
            # بررسی cluster-enabled
            if ! grep -q "^cluster-enabled yes" "$conf_file"; then
                print_warning "    ⚠ فایل $node_id: cluster-enabled فعال نیست"
                warnings_found=$((warnings_found + 1))
                if auto_fix_issues "cluster_disabled" "$conf_file"; then
                    print_message "    ✓ cluster-enabled فعال شد"
                    fixed_issues=$((fixed_issues + 1))
                    # نیاز به restart سرویس
                    if systemctl is-active --quiet redis-$node_id.service 2>/dev/null; then
                        print_message "    در حال restart سرویس..."
                        systemctl restart redis-$node_id.service
                        sleep 2
                    fi
                else
                    failed_fixes=$((failed_fixes + 1))
                fi
            fi
        done
    fi
    echo ""
    
    # 6. بررسی سرویس‌های systemd
    echo -e "${BLUE}[6] بررسی سرویس‌های Redis${NC}"
    REDIS_SERVICES=$(systemctl list-units --type=service --all | grep "redis-" | awk '{print $1}')
    if [ -z "$REDIS_SERVICES" ]; then
        print_warning "  ⚠ هیچ سرویس Redis یافت نشد"
        warnings_found=$((warnings_found + 1))
    else
        SERVICE_COUNT=$(echo "$REDIS_SERVICES" | wc -l)
        print_message "  ✓ $SERVICE_COUNT سرویس Redis یافت شد"
        
        for service in $REDIS_SERVICES; do
            if systemctl is-active --quiet "$service" 2>/dev/null; then
                print_message "    ✓ $service: فعال"
            else
                print_error "    ✗ $service: غیرفعال"
                issues_found=$((issues_found + 1))
                
                # بررسی دلیل خطا و رفع خودکار
                if systemctl is-failed --quiet "$service" 2>/dev/null; then
                    print_error "      علت: سرویس failed است"
                    if auto_fix_issues "service_failed" "$service"; then
                        print_message "      ✓ سرویس با موفقیت راه‌اندازی شد"
                        fixed_issues=$((fixed_issues + 1))
                    else
                        print_error "      ✗ نتوانست سرویس را راه‌اندازی کند"
                        print_message "      برای مشاهده لاگ: journalctl -u $service -n 20"
                        failed_fixes=$((failed_fixes + 1))
                    fi
                else
                    # سرویس failed نیست، فقط غیرفعال است
                    if auto_fix_issues "service_inactive" "$service"; then
                        print_message "      ✓ سرویس با موفقیت راه‌اندازی شد"
                        fixed_issues=$((fixed_issues + 1))
                    else
                        print_error "      ✗ نتوانست سرویس را راه‌اندازی کند"
                        failed_fixes=$((failed_fixes + 1))
                    fi
                fi
            fi
        done
    fi
    echo ""
    
    # 7. بررسی پورت‌ها
    echo -e "${BLUE}[7] بررسی پورت‌های Redis${NC}"
    for conf_file in $CONFIG_FILES; do
        if [ ! -f "$conf_file" ]; then
            continue
        fi
        
        port=$(grep "^port" "$conf_file" | awk '{print $2}')
        node_id=$(basename "$conf_file" | sed 's/redis-\(.*\)\.conf/\1/')
        
        if [ -n "$port" ]; then
            if netstat -tuln 2>/dev/null | grep -q ":$port " || ss -tuln 2>/dev/null | grep -q ":$port "; then
                print_message "    ✓ پورت $port (node: $node_id): در حال گوش دادن"
            else
                print_error "    ✗ پورت $port (node: $node_id): در حال گوش دادن نیست"
                issues_found=$((issues_found + 1))
                # سعی در راه‌اندازی سرویس
                if systemctl is-active --quiet redis-$node_id.service 2>/dev/null; then
                    print_warning "      سرویس فعال است اما پورت گوش نمی‌دهد - ممکن است مشکل کانفیگ باشد"
                else
                    if auto_fix_issues "service_inactive" "redis-$node_id.service"; then
                        sleep 2
                        if netstat -tuln 2>/dev/null | grep -q ":$port " || ss -tuln 2>/dev/null | grep -q ":$port "; then
                            print_message "      ✓ پورت اکنون در حال گوش دادن است"
                            fixed_issues=$((fixed_issues + 1))
                        else
                            failed_fixes=$((failed_fixes + 1))
                        fi
                    else
                        failed_fixes=$((failed_fixes + 1))
                    fi
                fi
            fi
        fi
    done
    echo ""
    
    # 8. بررسی اتصال به cluster
    echo -e "${BLUE}[8] بررسی اتصال به Cluster${NC}"
    ACTIVE_NODES=()
    for conf_file in $CONFIG_FILES; do
        if [ ! -f "$conf_file" ]; then
            continue
        fi
        
        node_id=$(basename "$conf_file" | sed 's/redis-\(.*\)\.conf/\1/')
        port=$(grep "^port" "$conf_file" | awk '{print $2}')
        
        if [ -z "$port" ]; then
            continue
        fi
        
        # بررسی فعال بودن سرویس
        if systemctl is-active --quiet redis-$node_id.service 2>/dev/null; then
            ACTIVE_NODES+=("$node_id:$port")
        fi
    done
    
    if [ ${#ACTIVE_NODES[@]} -eq 0 ]; then
        print_error "  ✗ هیچ node فعالی یافت نشد"
        issues_found=$((issues_found + 1))
    else
        print_message "  ✓ ${#ACTIVE_NODES[@]} node فعال یافت شد"
        
        # تست اتصال به اولین node
        FIRST_NODE=$(echo "${ACTIVE_NODES[0]}" | cut -d: -f2)
        FIRST_NODE_ID=$(echo "${ACTIVE_NODES[0]}" | cut -d: -f1)
        FIRST_CONF="/etc/redis/redis-$FIRST_NODE_ID.conf"
        
        NODE_IP=$(hostname -I | awk '{print $1}')
        CLUSTER_PASSWORD=""
        if grep -q "^requirepass" "$FIRST_CONF"; then
            CLUSTER_PASSWORD=$(grep "^requirepass" "$FIRST_CONF" | awk '{print $2}')
        fi
        
        # تست ping
        if [ -n "$CLUSTER_PASSWORD" ]; then
            if $REDIS_CLI_PATH -a "$CLUSTER_PASSWORD" -h $NODE_IP -p $FIRST_NODE ping > /dev/null 2>&1; then
                print_message "    ✓ اتصال به node $FIRST_NODE_ID موفق است"
                
                # بررسی cluster
                CLUSTER_INFO=$($REDIS_CLI_PATH -a "$CLUSTER_PASSWORD" -h $NODE_IP -p $FIRST_NODE --cluster nodes 2>/dev/null)
                if [ -n "$CLUSTER_INFO" ]; then
                    TOTAL_NODES=$(echo "$CLUSTER_INFO" | wc -l)
                    CONNECTED_NODES=$(echo "$CLUSTER_INFO" | grep -c "connected" || echo "0")
                    print_message "    ✓ Cluster فعال است (تعداد node ها: $TOTAL_NODES, متصل: $CONNECTED_NODES)"
                    
                    # بررسی node های قطع شده
                    DISCONNECTED=$(echo "$CLUSTER_INFO" | grep -v "connected" | wc -l)
                    if [ "$DISCONNECTED" -gt 0 ]; then
                        print_warning "    ⚠ $DISCONNECTED node قطع شده است"
                        warnings_found=$((warnings_found + 1))
                    fi
                else
                    print_warning "    ⚠ این node در حالت standalone است (cluster نیست)"
                    warnings_found=$((warnings_found + 1))
                fi
            else
                print_error "    ✗ نمی‌توان به node $FIRST_NODE_ID متصل شد"
                issues_found=$((issues_found + 1))
            fi
        else
            if $REDIS_CLI_PATH -h $NODE_IP -p $FIRST_NODE ping > /dev/null 2>&1; then
                print_message "    ✓ اتصال به node $FIRST_NODE_ID موفق است"
                
                CLUSTER_INFO=$($REDIS_CLI_PATH -h $NODE_IP -p $FIRST_NODE --cluster nodes 2>/dev/null)
                if [ -n "$CLUSTER_INFO" ]; then
                    TOTAL_NODES=$(echo "$CLUSTER_INFO" | wc -l)
                    CONNECTED_NODES=$(echo "$CLUSTER_INFO" | grep -c "connected" || echo "0")
                    print_message "    ✓ Cluster فعال است (تعداد node ها: $TOTAL_NODES, متصل: $CONNECTED_NODES)"
                else
                    print_warning "    ⚠ این node در حالت standalone است (cluster نیست)"
                    warnings_found=$((warnings_found + 1))
                fi
            else
                print_error "    ✗ نمی‌توان به node $FIRST_NODE_ID متصل شد"
                issues_found=$((issues_found + 1))
            fi
        fi
    fi
    echo ""
    
    # 9. بررسی فایروال
    echo -e "${BLUE}[9] بررسی فایروال${NC}"
    if command -v ufw &> /dev/null; then
        if ufw status | grep -q "Status: active"; then
            print_message "  ✓ UFW فعال است"
            # بررسی قوانین Redis
            REDIS_RULES=$(ufw status | grep -c "6379\|16379" || echo "0")
            if [ "$REDIS_RULES" -gt 0 ]; then
                print_message "    ✓ قوانین فایروال برای Redis تنظیم شده است"
            else
                print_warning "    ⚠ قوانین فایروال برای Redis تنظیم نشده است"
                warnings_found=$((warnings_found + 1))
                if auto_fix_issues "firewall_rules" ""; then
                    print_message "    ✓ قوانین فایروال اضافه شد"
                    fixed_issues=$((fixed_issues + 1))
                else
                    failed_fixes=$((failed_fixes + 1))
                fi
            fi
        else
            print_warning "  ⚠ UFW غیرفعال است"
            warnings_found=$((warnings_found + 1))
        fi
    elif command -v firewall-cmd &> /dev/null; then
        if firewall-cmd --state 2>/dev/null | grep -q "running"; then
            print_message "  ✓ firewalld فعال است"
            REDIS_RULES=$(firewall-cmd --list-ports 2>/dev/null | grep -c "6379\|16379" || echo "0")
            if [ "$REDIS_RULES" -gt 0 ]; then
                print_message "    ✓ قوانین فایروال برای Redis تنظیم شده است"
            else
                print_warning "    ⚠ قوانین فایروال برای Redis تنظیم نشده است"
                warnings_found=$((warnings_found + 1))
                if auto_fix_issues "firewall_rules" ""; then
                    print_message "    ✓ قوانین فایروال اضافه شد"
                    fixed_issues=$((fixed_issues + 1))
                else
                    failed_fixes=$((failed_fixes + 1))
                fi
            fi
        else
            print_warning "  ⚠ firewalld غیرفعال است"
            warnings_found=$((warnings_found + 1))
        fi
    else
        print_warning "  ⚠ هیچ فایروالی یافت نشد"
        warnings_found=$((warnings_found + 1))
    fi
    echo ""
    
    # 10. بررسی دسترسی فایل‌ها
    echo -e "${BLUE}[10] بررسی دسترسی فایل‌ها${NC}"
    for conf_file in $CONFIG_FILES; do
        if [ ! -f "$conf_file" ]; then
            continue
        fi
        
        node_id=$(basename "$conf_file" | sed 's/redis-\(.*\)\.conf/\1/')
        perms=$(stat -c "%a" "$conf_file" 2>/dev/null || stat -f "%OLp" "$conf_file" 2>/dev/null)
        
        # بررسی مالکیت فایل
        file_owner=$(stat -c "%U" "$conf_file" 2>/dev/null || stat -f "%Su" "$conf_file" 2>/dev/null)
        if [ "$file_owner" != "$REDIS_USER" ]; then
            print_error "    ✗ فایل $node_id: مالکیت اشتباه (مالک: $file_owner, باید: $REDIS_USER)"
            print_error "      این مشکل باعث خطای 'Permission denied' می‌شود"
            issues_found=$((issues_found + 1))
            if auto_fix_issues "config_permission_denied" "$conf_file"; then
                print_message "    ✓ مالکیت و دسترسی فایل اصلاح شد"
                fixed_issues=$((fixed_issues + 1))
                # restart سرویس اگر فعال است
                if systemctl is-active --quiet redis-$node_id.service 2>/dev/null; then
                    print_message "    در حال restart سرویس..."
                    systemctl restart redis-$node_id.service
                    sleep 2
                fi
            else
                failed_fixes=$((failed_fixes + 1))
            fi
        elif [ "$perms" != "600" ] && [ "$perms" != "640" ] && [ "$perms" != "644" ]; then
            print_warning "    ⚠ فایل $node_id: دسترسی $perms (پیشنهاد: 640)"
            warnings_found=$((warnings_found + 1))
            if auto_fix_issues "wrong_permissions" "$conf_file"; then
                print_message "    ✓ دسترسی فایل اصلاح شد"
                fixed_issues=$((fixed_issues + 1))
            else
                failed_fixes=$((failed_fixes + 1))
            fi
        else
            print_message "    ✓ فایل $node_id: دسترسی مناسب ($perms, مالک: $file_owner)"
        fi
    done
    
    # بررسی دسترسی دایرکتوری /etc/redis
    if [ -d "/etc/redis" ]; then
        redis_dir_owner=$(stat -c "%U" /etc/redis 2>/dev/null || stat -f "%Su" /etc/redis 2>/dev/null)
        if [ "$redis_dir_owner" != "$REDIS_USER" ] && [ "$redis_dir_owner" != "root" ]; then
            print_warning "  ⚠ دایرکتوری /etc/redis: مالکیت نامناسب"
            chown $REDIS_USER:$REDIS_USER /etc/redis 2>/dev/null
            chmod 755 /etc/redis 2>/dev/null
            print_message "  ✓ دسترسی دایرکتوری اصلاح شد"
        fi
    fi
    echo ""
    
    # 11. بررسی لاگ‌های خطا
    echo -e "${BLUE}[11] بررسی لاگ‌های خطا${NC}"
    for conf_file in $CONFIG_FILES; do
        if [ ! -f "$conf_file" ]; then
            continue
        fi
        
        node_id=$(basename "$conf_file" | sed 's/redis-\(.*\)\.conf/\1/')
        logfile=$(grep "^logfile" "$conf_file" | awk '{print $2}')
        
        if [ -n "$logfile" ] && [ -f "$logfile" ]; then
            ERROR_COUNT=$(grep -i "error\|fatal\|critical" "$logfile" 2>/dev/null | tail -5 | wc -l)
            if [ "$ERROR_COUNT" -gt 0 ]; then
                print_warning "    ⚠ فایل لاگ $node_id: $ERROR_COUNT خطای اخیر یافت شد"
                print_message "      برای مشاهده: tail -20 $logfile"
                warnings_found=$((warnings_found + 1))
            else
                print_message "    ✓ فایل لاگ $node_id: بدون خطا"
            fi
        fi
        
        # بررسی journalctl
        if systemctl is-active --quiet redis-$node_id.service 2>/dev/null; then
            JOURNAL_ERRORS=$(journalctl -u redis-$node_id.service -n 10 --no-pager 2>/dev/null | grep -i "error\|fatal" | wc -l)
            if [ "$JOURNAL_ERRORS" -gt 0 ]; then
                print_warning "    ⚠ سرویس $node_id: خطا در journalctl یافت شد"
                print_message "      برای مشاهده: journalctl -u redis-$node_id.service -n 20"
                warnings_found=$((warnings_found + 1))
            fi
        fi
    done
    echo ""
    
    # خلاصه
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}   خلاصه عیب‌یابی و رفع خودکار${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
    
    if [ $issues_found -eq 0 ] && [ $warnings_found -eq 0 ]; then
        print_message "✓ همه چیز به نظر درست است! هیچ مشکلی یافت نشد."
    else
        if [ $fixed_issues -gt 0 ]; then
            print_message "✓ $fixed_issues مشکل به صورت خودکار رفع شد"
        fi
        if [ $failed_fixes -gt 0 ]; then
            print_error "✗ $failed_fixes مشکل نتوانست به صورت خودکار رفع شود"
        fi
        if [ $issues_found -gt 0 ]; then
            print_error "✗ $issues_found مشکل جدی یافت شد"
        fi
        if [ $warnings_found -gt 0 ]; then
            print_warning "⚠ $warnings_found هشدار یافت شد"
        fi
    fi
    echo ""
    
    # پیشنهادات
    if [ $issues_found -gt 0 ] || [ $warnings_found -gt 0 ]; then
        echo -e "${YELLOW}پیشنهادات:${NC}"
        echo "  1. برای مشاهده وضعیت سرویس‌ها: systemctl status redis-*"
        echo "  2. برای مشاهده لاگ‌ها: journalctl -u redis-* -f"
        echo "  3. برای بررسی اتصال: redis-cli -p <port> ping"
        echo "  4. برای بررسی cluster: redis-cli --cluster nodes <ip>:<port>"
        echo ""
    fi
    
    read -p "برای بازگشت به منو Enter را فشار دهید..."
}

# منوی اصلی
main_menu() {
    clear
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}   Redis Cluster Setup Script${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
    echo "1) راه‌اندازی Master Node (سرور اولیه)"
    echo "2) راه‌اندازی Replica/Slave Node (سرور اسکیل)"
    echo "3) افزودن Node جدید به Cluster (اسکیل)"
    echo "4) افزودن IP مجاز به تمام node های cluster"
    echo "5) بررسی وضعیت Cluster"
    echo "6) عیب‌یابی Cluster"
    echo "7) خروج"
    echo ""
    read -p "گزینه مورد نظر را انتخاب کنید (1-7): " choice
    
    case $choice in
        1)
            setup_master_node
            ;;
        2)
            setup_replica_node
            ;;
        3)
            scale_cluster
            ;;
        4)
            add_allowed_ip
            read -p "برای بازگشت به منو Enter را فشار دهید..."
            main_menu
            ;;
        5)
            show_cluster_status
            main_menu
            ;;
        6)
            diagnose_cluster
            main_menu
            ;;
        7)
            print_message "خروج از اسکریپت"
            exit 0
            ;;
        *)
            print_error "گزینه نامعتبر"
            sleep 2
            main_menu
            ;;
    esac
}

# اجرای اصلی
main() {
    check_root
    
    # بررسی نصب Redis
    if check_redis_installed; then
        print_message "Redis قبلاً نصب شده است"
        print_message "مستقیماً به منو می‌رویم..."
        sleep 1
        
        # فقط بررسی وابستگی‌های ضروری
        if ! check_essential_dependencies; then
            print_warning "برخی وابستگی‌های ضروری نصب نشده‌اند"
            read -p "آیا می‌خواهید آن‌ها را نصب کنید؟ (y/n): " install_deps
            if [ "$install_deps" = "y" ] || [ "$install_deps" = "Y" ]; then
                install_dependencies
            fi
        fi
        
        # اطمینان از وجود دایرکتوری‌ها
        create_directories
        
        # نمایش منو
        main_menu
    else
        print_message "شروع نصب و راه‌اندازی Redis Cluster..."
        
        # نصب وابستگی‌ها و Redis
        install_dependencies
        create_redis_user
        install_redis
        create_directories
        
        # نمایش منو
        main_menu
        
        print_message "راه‌اندازی با موفقیت انجام شد!"
        print_message "برای بررسی وضعیت: systemctl status redis-*"
        print_message "برای مشاهده لاگ‌ها: tail -f $REDIS_LOG_DIR/redis-*.log"
        
        if [ -n "$REDIS_PASSWORD" ]; then
            # ذخیره رمز عبور در فایل امن
            PASSWORD_FILE="/root/redis_password_$(date +%Y%m%d_%H%M%S).txt"
            echo "Redis Password: $REDIS_PASSWORD" > "$PASSWORD_FILE"
            echo "Generated: $(date)" >> "$PASSWORD_FILE"
            chmod 600 "$PASSWORD_FILE"
            
            print_warning "=========================================="
            print_warning "رمز عبور Redis: $REDIS_PASSWORD"
            print_warning "رمز عبور در فایل ذخیره شد: $PASSWORD_FILE"
            print_warning "لطفاً این رمز عبور را در جای امنی ذخیره کنید!"
            print_warning "=========================================="
        fi
    fi
}

# اجرای اسکریپت
main

