# مستند راهنمای استفاده از اسکریپت Redis Cluster Setup

## فهرست مطالب
1. [معرفی](#معرفی)
2. [پیش‌نیازها](#پیش‌نیازها)
3. [نصب و راه‌اندازی اولیه](#نصب-و-راه‌اندازی-اولیه)
4. [راه‌اندازی سرور اول (Master Node)](#راه‌اندازی-سرور-اول-master-node)
5. [راه‌اندازی سرور دوم (Replica/Slave Node)](#راه‌اندازی-سرور-دوم-replicaslave-node)
6. [راه‌اندازی سرور سوم و بیشتر](#راه‌اندازی-سرور-سوم-و-بیشتر)
7. [افزودن Node جدید به Cluster](#افزودن-node-جدید-به-cluster)
8. [نحوه کار Failover](#نحوه-کار-failover)
9. [مدیریت IP های مجاز](#مدیریت-ip-های-مجاز)
10. [بررسی وضعیت Cluster](#بررسی-وضعیت-cluster)
11. [عیب‌یابی و رفع مشکلات](#عیب‌یابی-و-رفع-مشکلات)
12. [دستورات مفید](#دستورات-مفید)

---

## معرفی

این اسکریپت برای راه‌اندازی و مدیریت Redis Cluster طراحی شده است. با استفاده از این اسکریپت می‌توانید:

- راه‌اندازی Master Node (سرور اولیه)
- راه‌اندازی Replica/Slave Node (سرورهای پشتیبان)
- ایجاد Cluster با چندین Node
- افزودن Node جدید به Cluster موجود
- مدیریت Failover خودکار
- بررسی وضعیت Cluster
- عیب‌یابی و رفع خودکار مشکلات

---

## پیش‌نیازها

- سیستم عامل: Ubuntu/Debian یا CentOS/RHEL
- دسترسی root (sudo)
- اتصال به اینترنت (برای دانلود Redis)
- حداقل 3 سرور برای Cluster کامل (یا 1 سرور برای تست)

---

## نصب و راه‌اندازی اولیه

### مرحله 1: دانلود و آماده‌سازی اسکریپت

```bash
# دانلود اسکریپت (اگر از git clone استفاده می‌کنید)
cd /path/to/cluster

# یا ایجاد فایل اسکریپت
nano redis_cluster_setup.sh
# محتوای اسکریپت را در این فایل قرار دهید
```

### مرحله 2: اعطای دسترسی اجرا

```bash
chmod +x redis_cluster_setup.sh
```

### مرحله 3: اجرای اسکریپت

```bash
sudo ./redis_cluster_setup.sh
```

اسکریپت به صورت خودکار:
- وابستگی‌های لازم را نصب می‌کند
- Redis را دانلود و نصب می‌کند
- کاربر Redis را ایجاد می‌کند
- دایرکتوری‌های لازم را می‌سازد
- منوی اصلی را نمایش می‌دهد

---

## راه‌اندازی سرور اول (Master Node)

### سناریو: شما یک سرور جدید دارید و می‌خواهید اولین Node را راه‌اندازی کنید

### مراحل:

1. **اجرای اسکریپت:**
   ```bash
   sudo ./redis_cluster_setup.sh
   ```

2. **انتخاب گزینه 1: راه‌اندازی Master Node**

3. **تنظیمات امنیتی:**
   - **رمز عبور Redis:** 
     - `y` برای تنظیم رمز عبور (پیشنهاد می‌شود)
     - می‌توانید رمز عبور خود را وارد کنید یا Enter بزنید تا به صورت خودکار تولید شود
     - **⚠️ مهم:** رمز عبور تولید شده را در جای امنی ذخیره کنید!
   
   - **IP های مجاز:**
     - می‌توانید IP های خاص یا subnet را وارد کنید
     - مثال: `127.0.0.1,192.168.1.0/24`
     - پیش‌فرض: `127.0.0.1` (فقط localhost)
   
   - **فایروال:**
     - `y` برای تنظیم خودکار فایروال (پیشنهاد می‌شود)

4. **انتخاب نوع راه‌اندازی:**
   - **حالت Cluster (پیشنهاد می‌شود):**
     - `y` برای استفاده از Cluster
     - تعداد Node ها را وارد کنید (حداقل 3)
     - اسکریپت به صورت خودکار چندین Node روی همین سرور ایجاد می‌کند
   
   - **حالت Standalone (Master-Slave ساده):**
     - `n` برای حالت ساده
     - فقط یک Master Node ایجاد می‌شود

### خروجی پس از راه‌اندازی موفق:

```
Master Node با موفقیت راه‌اندازی شد!
IP سرور: 192.168.1.100
Port: 6379
برای اتصال: redis-cli -a 'your_password' -p 6379
```

### بررسی وضعیت:

```bash
# بررسی سرویس
systemctl status redis-master.service

# یا برای Cluster
systemctl status redis-node1.service
systemctl status redis-node2.service
systemctl status redis-node3.service

# تست اتصال
redis-cli -a 'your_password' -p 6379 ping
# پاسخ: PONG
```

### اطلاعات مهم برای سرورهای بعدی:

- **IP سرور:** (مثلاً `192.168.1.100`)
- **Port:** (مثلاً `6379`)
- **رمز عبور:** (که در مرحله قبل تنظیم کردید)

---

## راه‌اندازی سرور دوم (Replica/Slave Node)

### سناریو: شما یک سرور دوم دارید و می‌خواهید آن را به عنوان Replica به سرور اول متصل کنید

### مراحل:

1. **اجرای اسکریپت در سرور دوم:**
   ```bash
   sudo ./redis_cluster_setup.sh
   ```

2. **انتخاب گزینه 2: راه‌اندازی Replica/Slave Node**

3. **اطلاعات Master:**
   - **IP سرور Master:** IP سرور اول را وارد کنید (مثلاً `192.168.1.100`)
   - **Port سرور Master:** Port سرور اول را وارد کنید (پیش‌فرض: `6379`)

4. **تنظیمات امنیتی:**
   - **رمز عبور Master:**
     - `y` اگر Master از رمز عبور استفاده می‌کند
     - رمز عبور Master را وارد کنید (همان رمزی که در سرور اول تنظیم کردید)
   
   - **IP های مجاز:**
     - می‌توانید IP های مجاز را تنظیم کنید
     - پیش‌فرض: `0.0.0.0` (همه IP ها)
   
   - **فایروال:**
     - `y` برای تنظیم خودکار فایروال

5. **Port برای Replica:**
   - Port مورد نظر برای این Replica را وارد کنید
   - پیش‌فرض: `6380`
   - می‌توانید همان `6379` را استفاده کنید اگر در سرور دیگری هستید

### خروجی پس از راه‌اندازی موفق:

```
Replica Node با موفقیت راه‌اندازی شد!
متصل به Master: 192.168.1.100:6379
Port این Replica: 6380
برای اتصال: redis-cli -a 'your_password' -p 6380
```

### بررسی وضعیت Replication:

```bash
# بررسی سرویس
systemctl status redis-replica.service

# بررسی وضعیت Replication
redis-cli -a 'your_password' -p 6380 INFO replication

# خروجی باید شامل این باشد:
# role:slave
# master_host:192.168.1.100
# master_port:6379
# master_link_status:up
```

### نحوه کار Failover:

**اگر سرور اول (Master) از دسترس خارج شود:**

1. **Redis به صورت خودکار Failover انجام نمی‌دهد** (مگر اینکه Sentinel یا Cluster Mode فعال باشد)
2. **برای Failover دستی:**
   ```bash
   # در سرور دوم (Replica)
   redis-cli -a 'your_password' -p 6380
   
   # تبدیل Replica به Master
   SLAVEOF NO ONE
   
   # بررسی وضعیت
   INFO replication
   # باید role:master را نشان دهد
   ```

3. **برای اتصال مجدد Master:**
   - پس از رفع مشکل سرور اول، می‌توانید دوباره آن را به عنوان Master راه‌اندازی کنید
   - یا Replica را به Master تبدیل کنید و Master قبلی را به Replica تبدیل کنید

---

## راه‌اندازی سرور سوم و بیشتر

### سناریو 1: افزودن Replica دیگر برای Master

برای افزودن Replica سوم، چهارم و... همان مراحل **راه‌اندازی سرور دوم** را تکرار کنید:

1. اجرای اسکریپت در سرور جدید
2. انتخاب گزینه 2
3. وارد کردن IP و Port Master
4. وارد کردن رمز عبور

### سناریو 2: افزودن Node جدید به Cluster

اگر از حالت Cluster استفاده می‌کنید:

1. **اجرای اسکریپت در سرور جدید:**
   ```bash
   sudo ./redis_cluster_setup.sh
   ```

2. **انتخاب گزینه 3: افزودن Node جدید به Cluster**

3. **اطلاعات Cluster موجود:**
   - **IP یکی از Node های موجود:** IP یکی از Node های Cluster را وارد کنید
   - **Port Node موجود:** Port آن Node را وارد کنید

4. **تنظیمات امنیتی:**
   - **رمز عبور Cluster:** اگر Cluster از رمز عبور استفاده می‌کند، آن را وارد کنید
   - **IP های مجاز:** IP های مجاز را تنظیم کنید
   - **فایروال:** تنظیم خودکار فایروال

5. **Port برای Node جدید:**
   - Port مورد نظر برای Node جدید را وارد کنید
   - پیش‌فرض: `6380`

### خروجی:

```
Node جدید با موفقیت به cluster اضافه شد!
برای اتصال: redis-cli -a 'your_password' -c -p 6380
```

**نکته:** در حالت Cluster، Redis به صورت خودکار Failover انجام می‌دهد. اگر یک Master Node از دسترس خارج شود، یکی از Replica ها به صورت خودکار به Master تبدیل می‌شود.

---

## افزودن Node جدید به Cluster

### مراحل کامل:

1. **در سرور جدید:**
   ```bash
   sudo ./redis_cluster_setup.sh
   # انتخاب گزینه 3
   ```

2. **وارد کردن اطلاعات:**
   - IP و Port یکی از Node های موجود
   - رمز عبور Cluster
   - Port برای Node جدید

3. **اسکریپت به صورت خودکار:**
   - Node جدید را راه‌اندازی می‌کند
   - به Cluster متصل می‌کند
   - Slot ها را توزیع می‌کند

### بررسی:

```bash
# بررسی وضعیت Cluster
redis-cli -a 'your_password' -c -p 6379 --cluster nodes

# باید Node جدید را در لیست ببینید
```

---

## نحوه کار Failover

### حالت 1: Master-Slave ساده (Standalone)

در این حالت، Failover خودکار نیست. باید به صورت دستی انجام شود:

#### اگر Master از دسترس خارج شود:

1. **بررسی وضعیت:**
   ```bash
   # در سرور Replica
   redis-cli -a 'password' -p 6380 INFO replication
   # master_link_status:down را می‌بینید
   ```

2. **تبدیل Replica به Master:**
   ```bash
   redis-cli -a 'password' -p 6380
   SLAVEOF NO ONE
   ```

3. **به‌روزرسانی اپلیکیشن:**
   - آدرس Redis در اپلیکیشن را به IP و Port سرور جدید تغییر دهید

4. **پس از رفع مشکل Master:**
   - می‌توانید Master قبلی را به Replica تبدیل کنید
   - یا دوباره به عنوان Master راه‌اندازی کنید

### حالت 2: Redis Cluster

در حالت Cluster، Failover به صورت خودکار انجام می‌شود:

#### نحوه کار:

1. **اگر یک Master Node از دسترس خارج شود:**
   - Cluster به صورت خودکار یکی از Replica ها را به Master تبدیل می‌کند
   - Slot های Master از دسترس خارج شده به Replica جدید منتقل می‌شوند
   - Cluster همچنان در دسترس است

2. **بررسی وضعیت:**
   ```bash
   redis-cli -a 'password' -c -p 6379 --cluster nodes
   ```

3. **مثال خروجی:**
   ```
   # قبل از Failover
   node1:6379 master - 0-5460
   node2:6379 master - 5461-10922
   node3:6379 master - 10923-16383
   
   # بعد از Failover (اگر node1 از دسترس خارج شود)
   node1:6379 master,fail - 0-5460
   node1-replica:6380 master - 0-5460  # تبدیل شده به Master
   node2:6379 master - 5461-10922
   node3:6379 master - 10923-16383
   ```

#### شرایط Failover خودکار:

- **حداقل یک Replica برای هر Master** باید وجود داشته باشد
- **اکثریت Master ها** باید در دسترس باشند
- **Cluster باید quorum داشته باشد** (بیش از نیمی از Master ها)

#### اگر Failover انجام نشد:

1. **بررسی لاگ:**
   ```bash
   journalctl -u redis-node1.service -n 50
   tail -f /var/log/redis/redis-node1.log
   ```

2. **بررسی وضعیت Cluster:**
   ```bash
   redis-cli -a 'password' -c -p 6379 CLUSTER INFO
   redis-cli -a 'password' -c -p 6379 --cluster nodes
   ```

3. **عیب‌یابی:**
   - از گزینه 6 در منوی اسکریپت استفاده کنید: "عیب‌یابی Cluster"

---

## مدیریت IP های مجاز

### افزودن IP جدید به تمام Node های Cluster

### مراحل:

1. **اجرای اسکریپت:**
   ```bash
   sudo ./redis_cluster_setup.sh
   ```

2. **انتخاب گزینه 4: افزودن IP مجاز به تمام node های cluster**

3. **اطلاعات:**
   - IP یکی از Node های Cluster
   - Port آن Node
   - رمز عبور Cluster (اگر دارد)
   - IP جدیدی که می‌خواهید اضافه کنید

4. **اسکریپت به صورت خودکار:**
   - تمام Node های محلی را پیدا می‌کند
   - IP جدید را به فایل کانفیگ هر Node اضافه می‌کند
   - سرویس‌ها را restart می‌کند

### مثال:

```bash
# فرض کنید می‌خواهید IP 192.168.1.50 را اضافه کنید
# اسکریپت به صورت خودکار:
# - /etc/redis/redis-node1.conf را به‌روزرسانی می‌کند
# - /etc/redis/redis-node2.conf را به‌روزرسانی می‌کند
# - /etc/redis/redis-node3.conf را به‌روزرسانی می‌کند
# - سرویس‌ها را restart می‌کند
```

### برای Node های در سرورهای دیگر:

اگر Node هایی در سرورهای دیگر دارید، باید همین دستور را در آن سرورها نیز اجرا کنید.

---

## بررسی وضعیت Cluster

### استفاده از اسکریپت:

1. **اجرای اسکریپت:**
   ```bash
   sudo ./redis_cluster_setup.sh
   ```

2. **انتخاب گزینه 5: بررسی وضعیت Cluster**

3. **خروجی شامل:**
   - اطلاعات کلی Cluster (تعداد Node ها، Master ها، Replica ها)
   - وضعیت Node های این سرور
   - نقش هر Node (Master/Replica)
   - Slot Range برای Master ها
   - IP های مجاز
   - وضعیت رمز عبور
   - لیست تمام Node های Cluster

### دستورات دستی:

```bash
# بررسی وضعیت Cluster
redis-cli -a 'password' -c -p 6379 CLUSTER INFO

# لیست تمام Node ها
redis-cli -a 'password' -c -p 6379 --cluster nodes

# بررسی Slot ها
redis-cli -a 'password' -c -p 6379 CLUSTER SLOTS

# بررسی وضعیت Replication
redis-cli -a 'password' -p 6379 INFO replication

# Ping
redis-cli -a 'password' -p 6379 PING
```

---

## عیب‌یابی و رفع مشکلات

### استفاده از ابزار عیب‌یابی اسکریپت:

1. **اجرای اسکریپت:**
   ```bash
   sudo ./redis_cluster_setup.sh
   ```

2. **انتخاب گزینه 6: عیب‌یابی Cluster**

3. **اسکریپت به صورت خودکار بررسی می‌کند:**
   - نصب Redis
   - وجود redis-cli
   - کاربر Redis
   - دایرکتوری‌ها
   - فایل‌های کانفیگ
   - سرویس‌های systemd
   - پورت‌ها
   - اتصال به Cluster
   - فایروال
   - دسترسی فایل‌ها
   - لاگ‌های خطا

4. **رفع خودکار مشکلات:**
   - اسکریپت سعی می‌کند مشکلات را به صورت خودکار رفع کند
   - مشکلاتی که نیاز به تایید دارند از شما سوال می‌پرسد

### مشکلات رایج و راه حل:

#### مشکل 1: سرویس Redis راه‌اندازی نمی‌شود

```bash
# بررسی لاگ
journalctl -u redis-node1.service -n 50

# بررسی فایل کانفیگ
cat /etc/redis/redis-node1.conf

# بررسی دسترسی فایل
ls -la /etc/redis/redis-node1.conf
# باید مالکیت redis:redis داشته باشد

# راه‌اندازی دستی
redis-server /etc/redis/redis-node1.conf
```

#### مشکل 2: نمی‌توان به Cluster متصل شد

```bash
# بررسی فایروال
ufw status
# یا
firewall-cmd --list-ports

# بررسی پورت
netstat -tuln | grep 6379
# یا
ss -tuln | grep 6379

# تست اتصال محلی
redis-cli -a 'password' -h 127.0.0.1 -p 6379 ping

# تست اتصال از راه دور
redis-cli -a 'password' -h <IP> -p 6379 ping
```

#### مشکل 3: Replica به Master متصل نمی‌شود

```bash
# بررسی فایل کانفیگ Replica
cat /etc/redis/redis-replica.conf
# باید شامل replicaof <master_ip> <master_port> باشد

# بررسی رمز عبور
# رمز عبور Replica باید با Master یکسان باشد

# بررسی فایروال
# پورت Master باید در فایروال باز باشد

# بررسی اتصال شبکه
ping <master_ip>
telnet <master_ip> <master_port>
```

#### مشکل 4: Failover انجام نمی‌شود

```bash
# بررسی وضعیت Cluster
redis-cli -a 'password' -c -p 6379 CLUSTER INFO
# cluster_state باید ok باشد

# بررسی تعداد Replica ها
redis-cli -a 'password' -c -p 6379 --cluster nodes
# هر Master باید حداقل یک Replica داشته باشد

# بررسی Quorum
# بیش از نیمی از Master ها باید در دسترس باشند
```

#### مشکل 5: Permission Denied

```bash
# اصلاح مالکیت فایل کانفیگ
chown redis:redis /etc/redis/redis-node1.conf
chmod 640 /etc/redis/redis-node1.conf

# اصلاح مالکیت دایرکتوری داده
chown -R redis:redis /var/lib/redis/node-1
chmod 700 /var/lib/redis/node-1

# اصلاح مالکیت دایرکتوری لاگ
chown -R redis:redis /var/log/redis
chmod 750 /var/log/redis
```

---

## دستورات مفید

### مدیریت سرویس‌ها:

```bash
# راه‌اندازی سرویس
systemctl start redis-node1.service

# توقف سرویس
systemctl stop redis-node1.service

# Restart سرویس
systemctl restart redis-node1.service

# بررسی وضعیت
systemctl status redis-node1.service

# فعال کردن در بوت
systemctl enable redis-node1.service

# غیرفعال کردن در بوت
systemctl disable redis-node1.service

# مشاهده لاگ
journalctl -u redis-node1.service -f
```

### دستورات Redis CLI:

```bash
# اتصال به Redis (Standalone)
redis-cli -a 'password' -p 6379

# اتصال به Redis Cluster
redis-cli -a 'password' -c -p 6379

# دستورات مفید در CLI:
PING                    # تست اتصال
INFO                    # اطلاعات سرور
INFO replication        # اطلاعات Replication
INFO cluster            # اطلاعات Cluster
CLUSTER INFO            # اطلاعات Cluster
CLUSTER NODES           # لیست Node ها
CLUSTER SLOTS           # لیست Slot ها
KEYS *                  # لیست تمام کلیدها
FLUSHALL                # پاک کردن تمام داده‌ها (⚠️ خطرناک)
CONFIG GET *            # دریافت تمام تنظیمات
```

### مدیریت Cluster:

```bash
# افزودن Node جدید به Cluster
redis-cli -a 'password' --cluster add-node <new_node_ip>:<port> <existing_node_ip>:<port>

# حذف Node از Cluster
redis-cli -a 'password' --cluster del-node <node_ip>:<port> <node_id>

# توزیع مجدد Slot ها
redis-cli -a 'password' --cluster reshard <node_ip>:<port>

# بررسی وضعیت Cluster
redis-cli -a 'password' --cluster check <node_ip>:<port>

# رفع مشکل Cluster
redis-cli -a 'password' --cluster fix <node_ip>:<port>
```

### پشتیبان‌گیری و بازیابی:

```bash
# پشتیبان‌گیری دستی
redis-cli -a 'password' -p 6379 BGSAVE

# بررسی فایل پشتیبان
ls -lh /var/lib/redis/node-1/dump-node1.rdb

# کپی فایل پشتیبان
cp /var/lib/redis/node-1/dump-node1.rdb /backup/

# بازیابی (توقف Redis، کپی فایل، راه‌اندازی مجدد)
systemctl stop redis-node1.service
cp /backup/dump-node1.rdb /var/lib/redis/node-1/
chown redis:redis /var/lib/redis/node-1/dump-node1.rdb
systemctl start redis-node1.service
```

### مانیتورینگ:

```bash
# مانیتورینگ دستورات در حال اجرا
redis-cli -a 'password' -p 6379 MONITOR

# مشاهده آمار لحظه‌ای
redis-cli -a 'password' -p 6379 INFO stats

# مشاهده اطلاعات حافظه
redis-cli -a 'password' -p 6379 INFO memory

# مشاهده اطلاعات کلاینت‌ها
redis-cli -a 'password' -p 6379 CLIENT LIST
```

---

## سناریوهای عملی

### سناریو 1: راه‌اندازی کامل Cluster با 3 سرور

#### سرور 1 (Master/Node1):
```bash
sudo ./redis_cluster_setup.sh
# گزینه 1: راه‌اندازی Master Node
# حالت Cluster: y
# تعداد Node: 3
# IP: 192.168.1.100
# Port: 6379, 6380, 6381
```

#### سرور 2 (Node2):
```bash
sudo ./redis_cluster_setup.sh
# گزینه 3: افزودن Node جدید به Cluster
# IP Node موجود: 192.168.1.100
# Port Node موجود: 6379
# Port Node جدید: 6379
```

#### سرور 3 (Node3):
```bash
sudo ./redis_cluster_setup.sh
# گزینه 3: افزودن Node جدید به Cluster
# IP Node موجود: 192.168.1.100
# Port Node موجود: 6379
# Port Node جدید: 6379
```

### سناریو 2: Failover در Cluster

1. **وضعیت اولیه:**
   - Master1: 192.168.1.100:6379
   - Replica1: 192.168.1.101:6379 (Replica از Master1)
   - Master2: 192.168.1.102:6379

2. **Master1 از دسترس خارج می‌شود:**
   ```bash
   # در سرور Master1
   systemctl stop redis-node1.service
   ```

3. **Cluster به صورت خودکار:**
   - Replica1 به Master تبدیل می‌شود
   - Slot های Master1 به Replica1 منتقل می‌شوند
   - Cluster همچنان در دسترس است

4. **بررسی:**
   ```bash
   redis-cli -a 'password' -c -p 6379 --cluster nodes
   # باید Replica1 را به عنوان Master ببینید
   ```

5. **بازیابی Master1:**
   ```bash
   # در سرور Master1
   systemctl start redis-node1.service
   # Master1 به صورت خودکار به Cluster متصل می‌شود
   # اما به عنوان Replica از Master جدید (Replica1)
   ```

### سناریو 3: افزودن IP جدید برای دسترسی از سرور دیگر

```bash
sudo ./redis_cluster_setup.sh
# گزینه 4: افزودن IP مجاز
# IP Node موجود: 192.168.1.100
# Port: 6379
# IP جدید: 192.168.1.200
# اسکریپت به صورت خودکار تمام Node های محلی را به‌روزرسانی می‌کند
```

---

## نکات مهم

### امنیت:

1. **همیشه از رمز عبور قوی استفاده کنید**
2. **IP های مجاز را محدود کنید** (فقط IP های مورد نیاز)
3. **فایروال را فعال نگه دارید**
4. **دستورات خطرناک را غیرفعال کنید** (FLUSHALL, CONFIG, etc.)
5. **از TLS/SSL استفاده کنید** (برای production)

### عملکرد:

1. **حداقل 3 Master Node** برای Cluster پایدار
2. **حداقل 1 Replica برای هر Master** برای Failover
3. **Quorum:** بیش از نیمی از Master ها باید در دسترس باشند
4. **شبکه:** از شبکه با تاخیر کم استفاده کنید

### پشتیبان‌گیری:

1. **به صورت منظم پشتیبان‌گیری کنید:**
   ```bash
   redis-cli -a 'password' -p 6379 BGSAVE
   ```

2. **فایل‌های RDB را در جای امن ذخیره کنید**

3. **AOF را برای persistence بهتر فعال کنید** (در فایل کانفیگ)

### مانیتورینگ:

1. **از ابزارهای مانیتورینگ استفاده کنید:**
   - Redis Commander
   - RedisInsight
   - Prometheus + Grafana

2. **لاگ‌ها را به صورت منظم بررسی کنید:**
   ```bash
   tail -f /var/log/redis/redis-node1.log
   journalctl -u redis-node1.service -f
   ```

---

## پشتیبانی و کمک

اگر با مشکلی مواجه شدید:

1. **از گزینه 6 در منوی اسکریپت استفاده کنید:** عیب‌یابی Cluster
2. **لاگ‌ها را بررسی کنید:**
   ```bash
   journalctl -u redis-* -n 100
   tail -100 /var/log/redis/*.log
   ```
3. **مستندات رسمی Redis را مطالعه کنید:**
   - https://redis.io/documentation
   - https://redis.io/topics/cluster-tutorial

---

## خلاصه دستورات سریع

```bash
# راه‌اندازی Master
sudo ./redis_cluster_setup.sh  # گزینه 1

# راه‌اندازی Replica
sudo ./redis_cluster_setup.sh  # گزینه 2

# افزودن Node به Cluster
sudo ./redis_cluster_setup.sh  # گزینه 3

# افزودن IP مجاز
sudo ./redis_cluster_setup.sh  # گزینه 4

# بررسی وضعیت
sudo ./redis_cluster_setup.sh  # گزینه 5

# عیب‌یابی
sudo ./redis_cluster_setup.sh  # گزینه 6

# اتصال به Redis
redis-cli -a 'password' -c -p 6379

# بررسی وضعیت Cluster
redis-cli -a 'password' -c -p 6379 --cluster nodes

# بررسی سرویس
systemctl status redis-node1.service
```

---

**نکته نهایی:** این اسکریپت برای تسهیل راه‌اندازی Redis Cluster طراحی شده است. برای محیط Production، حتماً تنظیمات امنیتی و مانیتورینگ را به درستی پیکربندی کنید.

