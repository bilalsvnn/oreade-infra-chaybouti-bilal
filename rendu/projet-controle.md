# Contrôle conçu : détecter une bascule de la VIP

Bilal Chaybouti - BTC2

## 1. La question d'exploitation

« Saurez-vous qu'une bascule a eu lieu cette nuit ? »

Une bascule automatique ne coupe le service que quelques secondes : le client ne voit rien. Mais elle veut dire que le nœud actif a eu un problème. Après une bascule, **on ne sait plus si l'ancien nœud peut reprendre** : on n'a peut-être plus de secours, et la cause est toujours là. Dans un service réparti, la redondance peut disparaître sans que personne ne le voie (le service a déjà tourné trois jours sur un seul nœud). Il faut donc rendre la bascule visible pour l'équipe.

## 2. Item et déclencheur

**Item** (existant, Lot 3)

| Hôte | Clé | Type | Intervalle |
|---|---|---|---|
| Zabbix server (adm) | `oreade.vip.carrier` | Zabbix agent, Character | 30 s |

La sonde lit l'en-tête `X-Served-By` de la VIP : `n1` ou `n2` (vide si la VIP ne répond pas).

**Déclencheur** : `Bascule de la VIP (porteur {ITEM.LASTVALUE})`

```
change(/Zabbix server/oreade.vip.carrier)=1
and length(last(/Zabbix server/oreade.vip.carrier))>0
and length(last(/Zabbix server/oreade.vip.carrier,#2))>0
```

En clair : le porteur a changé, il y a un porteur maintenant, et il y en avait un avant.

**Sévérité : Warning.** Le service marche encore (la VIP répond sur l'autre nœud), donc en dessous de « Cluster dégradé » (Average) et de « VIP indisponible » (High). Mais une action est attendue (vérifier l'ancien nœud), donc pas Information.

## 3. Preuve

Bascule provoquée le 17/12 : `pcs node standby n1` (VIP de n1 vers n2), puis `pcs node unstandby n1`.

```
2026-12-17 12:44:24 | Problem: Bascule de la VIP (porteur n2) | Problem started at 12:44:24 on 2026.12.17
Severity: Warning
Operational data: n2

2026-12-17 12:44:54 | Resolved in 30s: Bascule de la VIP (porteur n2) | Problem has been resolved at 12:44:54 on 2026.12.17
```

Le problème dure 30 s (une mesure), mais la trace reste dans `alerts.log` et dans l'historique de Problems : c'est ce que lit l'équipe le matin. Captures : `captures/lot4-bascule-problems.png`, `captures/lot4-bascule-alerts-log.png`.

## 4. Faux positif et limite

**Faux positif évité.** Pendant une simple panne du service, sans bascule, le porteur vaut `n1`, puis vide, puis `n1`. Avec `change()` seul, l'alerte serait levée deux fois alors que c'est toujours n1 qui sert. Les deux conditions `length(...)>0` ignorent la valeur vide : seul un vrai passage de `n1` à `n2` déclenche.

**Limite assumée.** Si la VIP est coupée longtemps puis revient sur l'autre nœud (`n1`, vide, `n2`), la bascule n'est pas vue. C'est acceptable : « VIP indisponible » (High) a déjà alerté pendant la coupure.

**Effet de bord découvert pendant le test.** Le standby de n1 a aussi levé « Split-brain suspecté » et « Cluster dégradé » : la sonde `cluster.nodes.online` ne comptait que la ligne `Online:` de `crm_mon`, où un nœud en standby n'apparaît pas. Corrigé dans le rôle Ansible (comptage des `online="true"` de la sortie XML). Contre-test : `nodes.online` = 2 sur les deux nœuds pendant le standby (`captures/lot4-contre-test-standby.png`).
