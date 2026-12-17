# Lot 3 - Réponses

Bilal Chaybouti - BTC2

## 1. Les deux situations détectées par « Split-brain suspecte »

Expression : `last(/n1/cluster.vip.local)+last(/n2/cluster.vip.local)>1 or (last(/n1/cluster.nodes.online)=1 and last(/n2/cluster.nodes.online)=1)`

1. **Les deux nœuds portent la VIP en même temps** (somme des `vip.local` > 1) : split-brain avéré, deux maîtres.
2. **Chaque nœud ne voit que lui-même** (`nodes.online` = 1 sur les deux) alors que Zabbix joint les deux : le lien entre n1 et n2 est coupé. Sans fencing et avec `no-quorum-policy=ignore`, chacun va prendre la VIP. C'est le split-brain en train d'arriver : une alerte précoce.

## 2. `enabled` de l'agent Zabbix et `enabled` de nginx

- **nginx est disabled** : c'est Pacemaker qui le démarre, sur un seul nœud, celui qui a la VIP. S'il était enabled, systemd le lancerait au boot sur les deux nœuds, hors du contrôle du cluster.
- **L'agent Zabbix est enabled** : c'est systemd qui le démarre, sur les deux nœuds, en permanence. Il doit tourner aussi sur le nœud passif, sinon on ne surveille plus le secours.

## 3. Problèmes rencontrés pendant les tests

| Symptôme | Cause | Correction |
|---|---|---|
| Panne de la VIP non détectée : plus de valeur pour `oreade.vip.http` | `curl --max-time 3` répondait en 3,05 s, au-delà du délai de 3 s de Zabbix : l'item passait en « not supported » | `--max-time 2` : la sonde répond `000` en 2,04 s |
| Alerte « Failed », `alerts.log` vide | Type de média sans modèle de message (« No message defined for media type ») | Ajout des modèles Problem et Problem recovery |

Leçon : une supervision non testée ne marche pas. Les deux défauts n'ont été vus qu'en provoquant une vraie panne.
