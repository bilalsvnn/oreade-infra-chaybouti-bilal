#!/bin/bash
# Notification Zabbix -> fichier. $1 = sujet, $2 = message
echo "$(date '+%F %T') | $1 | $2" >> /var/log/zabbix/alerts.log
