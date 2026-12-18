# Runbook OréadeTrack : fiches réflexes

Bilal Chaybouti - BTC2

Pour l'astreinte : une fiche par alerte Zabbix (la dernière anticipe une alerte à créer). Les alertes arrivent dans `/var/log/zabbix/alerts.log` sur adm (192.168.56.10). Les commandes `pcs` se lancent sur n1 (192.168.56.11) ou n2 (192.168.56.12).

---

## Alerte : VIP indisponible — sévérité High

**Ce que ça veut dire** : le site ne répond plus à son adresse publique (192.168.56.100).
**Impact client probable** : service coupé.
**Premières vérifications** (dans l'ordre) :
1. Depuis adm : `curl -s --max-time 3 http://192.168.56.100/health` -> attendu `ok`, puis `curl -si http://192.168.56.100/ | head -1` -> attendu `200` (ajout après ORE-2041 : `/health` ne lit aucun fichier).
2. Sur n1 : `sudo pcs status` -> 2 nœuds Online, `oreade_web` Started, pas de « Failed Resource Actions ».
3. Sur le nœud qui porte le groupe : `ip -br addr | grep 192.168.56.100` (VIP présente) et `systemctl is-active nginx` -> `active`.
4. Si l'alerte clignote (PROBLEM / RESOLVED en boucle, ajout après ORE-2043) : mesurer sur 10 essais depuis adm, `for i in $(seq 1 10); do curl -s -o /dev/null -w "%{http_code} " --max-time 2 http://192.168.56.100/; done`. Comparer avec le nombre de lignes dans `/var/log/nginx/access.log` du nœud actif : s'il en manque, la connexion est bloquée avant nginx -> `sudo nft list ruleset`.

**Actions autorisées** sans escalade : `sudo pcs resource enable oreade_web` si le groupe est désactivé ; `sudo pcs resource cleanup oreade_web` après un échec, pour relancer par le cluster.
**À ne surtout pas faire** : lancer nginx à la main (`systemctl start/restart nginx`) : c'est Pacemaker qui le gère. Pas de redémarrage de VM, pas de restauration de snapshot avant d'avoir la cause.
**Escalade** : responsable d'exploitation si le service n'est pas revenu après 15 min.

---

## Alerte : Cluster dégradé sur {HOST.NAME} — sévérité Average

**Ce que ça veut dire** : ce nœud ne voit plus qu'un seul membre du cluster sur deux.
**Impact client probable** : aucun pour l'instant (le service tourne sur le nœud restant), mais il n'y a plus de secours.
**Premières vérifications** (dans l'ordre) :
1. Depuis adm : `ping -c2 192.168.56.11` et `ping -c2 192.168.56.12` -> les deux nœuds sont-ils vivants ?
2. Sur un nœud joignable : `sudo pcs status` -> quel nœud est OFFLINE ou en standby ?
3. Sur le nœud absent : `systemctl is-active corosync pacemaker` -> les deux doivent être `active`.

**Actions autorisées** sans escalade : `sudo pcs cluster start` sur le nœud absent si corosync/pacemaker sont arrêtés ; `sudo pcs node unstandby <nœud>` si un standby a été oublié après une maintenance.
**À ne surtout pas faire** : remettre la VIP sur l'ancien nœud « pour revenir comme avant » (une bascule de plus = une coupure de plus). Ne pas arrêter le nœud qui porte le service.
**Escalade** : responsable d'exploitation si le nœud ne revient pas dans le cluster après 30 min (le service tourne sans secours).

---

## Alerte : Split-brain suspecté — sévérité Disaster

**Ce que ça veut dire** : soit les deux nœuds portent la VIP en même temps, soit chacun ne voit que lui-même alors que les deux sont vivants (lien entre eux coupé).
**Impact client probable** : données incohérentes (deux serveurs répondent à la même adresse, le client tombe sur l'un ou l'autre).
**Premières vérifications** (dans l'ordre) :
1. Sur n1 et sur n2 : `ip -br addr | grep 192.168.56.100` -> combien de nœuds ont la VIP ?
2. Sur n1 et sur n2 : `sudo pcs status` -> chacun voit-il l'autre Online ?
3. De n1 : `ping -c2 192.168.56.12` (et inversement) -> le lien entre les nœuds passe-t-il ?
4. Si le ping passe mais que le cluster voit l'autre OFFLINE (ajout après ORE-2042) : `sudo timeout 10 tcpdump -ni enp0s8 udp port 5405` sur chaque nœud -> le trafic Corosync passe-t-il dans les deux sens ?
5. Sur le nœud muet : `sudo nft list ruleset` -> une règle de pare-feu bloque-t-elle le port 5405 ?

**Actions autorisées** sans escalade : aucune action de réparation. Seulement observer et noter l'heure, les sorties de `pcs status` et qui porte la VIP.
**À ne surtout pas faire** : redémarrer un nœud ou lancer `pcs cluster stop --all` au hasard ; supprimer la VIP à la main. Rappel : le lab n'a pas de fencing (`stonith-enabled=false`, `no-quorum-policy=ignore`), rien ne protège d'une mauvaise manipulation.
**Escalade** : immédiate, responsable d'exploitation, avant toute action.

---

## Alerte : Bascule de la VIP (porteur {ITEM.LASTVALUE}) — sévérité Warning

**Ce que ça veut dire** : la VIP est passée d'un nœud à l'autre. Le service a survécu, mais l'ancien nœud a eu un problème.
**Impact client probable** : aucun (quelques secondes de coupure au moment de la bascule).
**Premières vérifications** (dans l'ordre) :
1. Sur adm : `grep -A6 'Bascule' /var/log/zabbix/alerts.log` -> heure et nouveau porteur.
2. Sur n1 : `sudo pcs status` -> l'ancien nœud est-il Online ? y a-t-il des « Failed Resource Actions » ?
3. Sur l'ancien nœud : `sudo journalctl -u pacemaker --since "<heure de la bascule>" | tail -30` -> la cause.

**Actions autorisées** sans escalade : `sudo pcs resource cleanup oreade_web` une fois la cause comprise, pour effacer l'échec et rendre l'ancien nœud à nouveau éligible.
**À ne surtout pas faire** : forcer le retour de la VIP sur l'ancien nœud (`pcs resource move`) : ça crée une 2e coupure et laisse une contrainte. Grâce à la stickiness, la VIP reste où elle est, c'est voulu.
**Escalade** : pas d'urgence la nuit ; à traiter le matin. Escalade si l'ancien nœud ne redevient pas sain dans la journée.

---

## Alerte : Page d'accueil en erreur — sévérité High (fiche ajoutée après ORE-2041 ; le déclencheur Zabbix sur `/` est à créer, voir action corrective)

**Ce que ça veut dire** : la VIP répond, `/health` est vert, mais la vraie page `/` ne renvoie pas 200.
**Impact client probable** : service coupé (le client ne voit pas le site), alors que la supervision santé reste verte.
**Premières vérifications** (dans l'ordre) :
1. Depuis adm : `curl -si http://192.168.56.100/ | head -1` et `curl -sI http://192.168.56.100/ | grep -i served` -> code et nœud qui sert.
2. Sur ce nœud : `sudo tail -5 /var/log/nginx/error.log` -> la raison du refus.
3. Sur ce nœud : `ls -l /var/www/oreade/` -> droits et présence de `index.html`.

**Actions autorisées** sans escalade : `ansible-playbook site.yml --check --diff --limit <nœud>`, puis sans `--check` : le rôle `web` remet le fichier dans l'état prévu.
**À ne surtout pas faire** : corriger le fichier à la main sans passer par Ansible (la différence ne serait pas tracée) ; relancer nginx « pour voir » (ça ne change pas les droits).
**Escalade** : responsable d'exploitation si Ansible ne voit aucune différence et que la page reste en erreur après 15 min.
