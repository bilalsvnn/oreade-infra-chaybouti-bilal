# Post-mortem ORE-2042 : split-brain du cluster oreade-ha

Bilal Chaybouti - BTC2 - vendredi 18/12/2026 - format sans recherche de coupable

## 1. Résumé

Le 18/12 de 10:37:49 à 10:47:20 (9 min 30 s), les deux nœuds du cluster ont cessé de se voir alors qu'ils étaient vivants. Chacun s'est cru seul et a démarré la VIP 192.168.56.100 : deux maîtres en même temps (split-brain). Cause déclenchante : une règle de pare-feu nft sur n2 bloquait le trafic Corosync (UDP 5405). Cause racine : un cluster à deux nœuds sans arbitre ni fencing, risque accepté sans être documenté. Résolu par la suppression de la règle.

## 2. Impact

- Pendant 9 min 30 s, deux serveurs répondaient à la même adresse : selon le cache ARP, un client tombait sur n1 ou sur n2. Risque de données incohérentes (deux versions du service actives en même temps).
- Le site a continué de répondre 200 : aucune coupure visible, ce qui rend l'incident d'autant plus dangereux.
- Pas de perte de données constatée (site statique dans le lab).

## 3. Chronologie

Sources : alertes Zabbix (Monitoring > Problems, `alerts.log`), chronologie tenue en direct (`rendu/chrono.txt`), sorties de commandes conservées dans `tp5-ORE-2042.md`.

| Heure | Événement | Source |
|---|---|---|
| 10:37:49 | Alerte « Cluster dégradé sur n1 » (Average) | Zabbix |
| 10:37:51 | Alerte « Cluster dégradé sur n2 » (Average) | Zabbix |
| 10:37:51 | Alerte « Split-brain suspecté » (Disaster) | Zabbix |
| 10:37:54 | Alerte « Bascule de la VIP (porteur n2) » (Warning) | Zabbix |
| 10:38:02 | Ticket ORE-2042 pris en charge | chrono.txt |
| 10:39:01 | Constat sur le tableau de bord : Cluster dégradé n1 et n2, porteur passé à n2 | chrono.txt |
| 10:40:27 | Ping de n1 et n2 depuis adm : les deux répondent, hypothèse « nœud mort » réfutée | chrono.txt |
| 10:42:51 | `ip -br addr` : VIP présente sur n1 ET n2, chacun voit l'autre OFFLINE : split-brain avéré | chrono.txt |
| 10:44:23 | Le Disaster et le Warning étaient cachés par le filtre du widget, vus dans Monitoring > Problems | chrono.txt |
| 10:44:23 | Ping n1 vers n2 OK, mais cluster OFFLINE : seul le trafic du cluster est en cause | chrono.txt |
| 10:45:30 | `tcpdump` udp/5405 sur n1 : paquets de .11 uniquement, rien de .12 | chrono.txt |
| 10:46:47 | `nft list ruleset` sur n2 : table `oreade_filtre`, `udp dport 5405 drop` en entrée et sortie | chrono.txt |
| 10:47:02 | Correction : `nft delete table inet oreade_filtre` sur n2 | chrono.txt |
| 10:47:19-21 | Alertes Split-brain et Cluster dégradé RESOLVED | Zabbix |
| 10:50:11 | Vérification : n1 n2 Online, VIP sur n2 uniquement, /health ok | chrono.txt |

Temps de détection : 2 s (alerte Disaster). Temps de diagnostic : 9 min. Temps total : 9 min 30 s.

## 4. Cause racine

**Cause déclenchante** : une règle nft ajoutée sur n2 jetait le trafic Corosync (UDP 5405) dans les deux sens.

**Cause racine** : le cluster est conçu à deux nœuds, sans troisième arbitre et sans fencing. Ce risque connu a été accepté pour le lab sans être documenté ni surveillé avant jeudi.

Les cinq pourquoi :

1. Pourquoi deux maîtres ? Chaque nœud a démarré la VIP de son côté.
2. Pourquoi chacun l'a-t-il démarrée ? Chacun croyait l'autre mort : Corosync ne passait plus (règle nft sur n2).
3. Pourquoi un nœud qui se croit seul a-t-il le droit de prendre la VIP ? STONITH est désactivé (personne ne peut éteindre l'autre pour s'en assurer) et `no-quorum-policy=ignore` (un nœud seul continue comme s'il avait la majorité).
4. Pourquoi ces protections sont-elles désactivées ? Avec deux nœuds, perdre l'un laisse 1 sur 2, ce n'est pas une majorité : sans `ignore`, le nœud restant arrêterait le service. Et le lab n'a aucun appareil de fencing pour éteindre une VM.
5. Pourquoi le cluster est-il construit ainsi ? Il n'y a pas de troisième vote (arbitre) : le risque de split-brain a été accepté sans être écrit ni surveillé.

La règle nft n'est qu'une étincelle : toute coupure du lien entre les nœuds (câble, mise à jour, erreur de manipulation) produirait le même split-brain tant que la cause racine reste.

## 5. Détection

- Bonne : « Split-brain suspecté » (Disaster) 2 s après le début, grâce au déclencheur conçu jeudi (deuxième condition : chaque nœud ne voit que lui-même). Le contrôle « Bascule de la VIP » a aussi alerté à 10:37:54.
- Défaut : le widget Problems du tableau de bord filtrait les sévérités (Average seulement). Le Disaster n'y apparaissait pas ; il a fallu ouvrir Monitoring > Problems.

## 6. Réponse et résolution

La fiche réflexe « Split-brain » du runbook a guidé les premières vérifications (qui porte la VIP, `pcs status` des deux côtés, ping entre les nœuds). Aucun redémarrage ni restauration de snapshot. Le diagnostic a demandé deux outils absents de la fiche (`tcpdump`, `nft list ruleset`), ajoutés depuis. Après la suppression de la règle, Pacemaker a résolu seul le conflit (une seule VIP).

## 7. Actions correctives

| # | Action | Type | Traite |
|---|---|---|---|
| 1 | Ajouter un troisième vote : `corosync-qdevice` sur adm, puis repasser `no-quorum-policy` à `stop` | technique | cause racine |
| 2 | Gérer le pare-feu des nœuds par Ansible (règles autorisant Corosync 5405, vérifiées par `--check --diff`) : toute règle ajoutée à la main est détectée | technique | cause déclenchante |
| 3 | Corriger le widget Problems du tableau de bord : toutes les sévérités cochées | technique | détection |
| 4 | Faire valider par un collègue toute modification de pare-feu sur les nœuds du cluster, avant de l'appliquer | non technique | cause déclenchante |
| 5 | Documenter dans le runbook les risques acceptés du lab (pas de fencing, quorum ignoré) et ajouter `tcpdump` / `nft list ruleset` à la fiche Split-brain (fait) | documentation | cause racine |

## 8. Leçons

- Un split-brain ne coupe pas le site : sans supervision dédiée, personne ne l'aurait vu.
- Un nœud qui ne répond pas au cluster n'est pas forcément mort : tester (ping depuis adm) avant de conclure.
- Un risque accepté doit être écrit et surveillé, sinon il est oublié.
- Un tableau de bord mal filtré peut cacher l'alerte la plus grave.
