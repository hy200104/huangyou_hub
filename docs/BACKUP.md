# 备份与恢复

## 三种备份方式

| 方式 | 怎么做 | 适用 |
|---|---|---|
| **后台一键备份** | 后台 → 系统设置 → 数据备份 → 点「立即备份」 | 日常，1 秒完成，自带数据校验 |
| **命令行备份** | `ssh 服务器 /usr/local/bin/studio-backup` | 没法登录后台时 |
| **拉到本地** | `./deploy/pull-backup.sh root@服务器` | 异地留存 |

服务器上**没有**定时备份任务，需要时自己点。

## 后台一键备份做了什么

点一次「立即备份」会依次做：

1. **一致性快照** —— `VACUUM INTO`，等写入结束才快照，不会拿到半截数据
2. **完整性检查** —— 打开快照跑 `PRAGMA integrity_check`，必须是 `ok`
3. **逐表比对行数** —— member / booking / settlement / payment_record /
   times_batch / card_txn / staff / app_config / audit_log / studio / recharge_plan
   和线上逐表对比，不一致会红字标出来
4. **压缩落盘** —— 存到 `/var/lib/studio/backups/`（数据盘），只留最近 30 份
5. **写审计日志** —— action `backup.create`，记录文件大小与校验结果

页面上会显示：上次备份时间、备份份数、占用空间、当前库大小、完整性与行数比对结果、最近 5 份列表。

## 现状：手动备份（不自动跑）

服务器上**没有**定时备份任务，需要时自己点。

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

## 恢复更早的备份

恢复 2026-11-17 之前的备份时，如果库里的 `track2_payment` 还是老约束
（`channel IN ('wechat','alipay','mock')`），现金收款会报 CHECK 失败。
需要手动重建这张表，或直接把 `docs/migrations/002_track2.sql` 里的建表语句
（已含 `cash`）执行一遍。历史迁移代码已从 `db.dart` 移除，避免每次启动都跑一遍。
