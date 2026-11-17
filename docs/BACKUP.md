# 备份与恢复

## 现状：手动备份（不自动跑）

服务器上**没有**定时备份任务，需要时自己拉。

## 拉一份备份到本地

```bash
cd studio-app

# 1. 让服务器先做一份当前备份
ssh root@171.80.8.181 /usr/local/bin/studio-backup

# 2. 拉最新那份到本地 backups-local/
./deploy/pull-backup.sh root@171.80.8.181
```

输出形如：

```
已下载: studio-20261117-135332.db.gz → backups-local/（本地共 1 份）
```

本地目录：`studio-app/backups-local/`
保留策略：最近 30 份，更早的自动删。

> `backups-local/` 已在 `.gitignore` 里 —— 里面有客户手机号，**不会**被推到 GitHub。

## 服务器上的备份在哪

```
/var/lib/studio/backups/studio-YYYYMMDD-HHMMSS.db.gz
```

`studio-backup` 脚本做的事：`sqlite3 .backup` 一致性快照 → gzip → 放到上面目录 → 清掉 30 天前的。

## 恢复（把备份灌回服务器）

```bash
# 1. 上传备份
scp backups-local/studio-20261117-135332.db.gz root@171.80.8.181:/tmp/restore.db.gz

# 2. 停服务、替换数据库、启动
ssh root@171.80.8.181 '
  systemctl stop studio
  cp /var/lib/studio/studio.db /var/lib/studio/studio.db.before-restore
  gunzip -c /tmp/restore.db.gz > /var/lib/studio/studio.db
  chown studio:studio /var/lib/studio/studio.db
  systemctl start studio
  systemctl is-active studio
'
```

## 什么时候该备份

| 时机 | 原因 |
|---|---|
| 批量开卡 / 大额充值前 | 操作错了能回滚 |
| 改价、改套餐前 | 配置改动可回退 |
| 活动上线前 | 流量高峰前留底 |
| 换服务器 / 迁移前 | 唯一的数据保险 |
