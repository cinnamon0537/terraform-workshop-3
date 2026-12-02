# Screenshot-Notizen – Terraform Workshop 3

Stand: 02.12.2026
Repo: https://github.com/cinnamon0537/terraform-workshop-3

Diese Datei ist die Arbeitsgrundlage für die Dokumentation (PDF). Pro Bild steht
drin, was zu sehen ist und ein Textvorschlag, den man als Bildunterschrift oder
Absatz übernehmen kann. Die Texte sind bewusst kurz, damit man sie anpassen kann.

## Umgebung

| Punkt | Wert |
| --- | --- |
| AWS Account | `471846189759` (AWS Academy Learner Lab, Rolle `voclabs`) |
| Region | `us-east-1` (N. Virginia) |
| Terraform | 1.14.0, AWS Provider 6.74.0 |
| State Backend | S3 Bucket `terraform-workshop-3-471846189759`, Key `terraform3/terraform.tfstate`, `use_lockfile = true` |
| Load Balancer | `terraform-workshop-3-1037911240.us-east-1.elb.amazonaws.com` |
| Ressourcen | 24 (2 Instanzen, ALB, Target Group, 2 Subnetze, 2 EIPs usw.) |

## Was die Konfiguration macht

`code/main.tf` baut ein eigenes VPC (`10.0.0.0/16`) mit Internet Gateway und
Routing Tabelle. Darin liegen zwei Subnetze in `us-east-1a` und `us-east-1b`,
weil ein Application Load Balancer mindestens zwei Availability Zones braucht.

In jedem Subnetz steht eine Ubuntu 24.04 Instanz (`t2.micro`) mit Apache. Die
Startseite enthält „Hello World – Server 1" bzw. „Server 2", damit man sieht,
welche Instanz gerade antwortet. Beide Instanzen hängen an einer eigenen
Netzwerkkarte mit Elastic IP, damit sie beim Booten Internet haben und Apache
installieren können.

Davor sitzt ein internet-facing Application Load Balancer auf Port 80. Er nimmt
die Anfragen an und leitet sie an die Target Group `terraform-workshop-3-web`
weiter, in der beide Instanzen als Targets eingetragen sind. Der Health Check
ruft alle 15 Sekunden `/` auf und erwartet HTTP 200.

Wichtig für die Sicherheit: Auf Port 80 darf **nur** der Load Balancer zu den
Instanzen. Die Security Group der Server erlaubt Ingress nur mit Verweis auf die
Security Group des Load Balancers (`referenced_security_group_id`), nicht von
`0.0.0.0/0`.

## Die Screenshots

### 01 – `terraform_init.png`
**Zeigt:** `terraform init -backend-config="bucket=$TF_STATE_BUCKET"` mit
„Terraform has been successfully initialized!". Man sieht auch, dass der
Provider aus dem Lockfile verwendet wird (AWS 6.74.0).

**Textvorschlag:** Terraform initialisiert das Arbeitsverzeichnis. Dabei wird das
S3 Backend mit dem Bucket Namen verbunden und der AWS Provider aus dem
`.terraform.lock.hcl` geladen. Der State liegt dadurch nicht lokal, sondern im
Bucket, damit die GitHub Workflows denselben Stand verwenden.

### 02 – `terraform_validate.png`
**Zeigt:** `terraform validate` mit „Success! The configuration is valid."

**Textvorschlag:** Terraform prüft die Syntax und die Referenzen zwischen den
Ressourcen, ohne etwas in AWS zu verändern. Damit fallen Tippfehler auf, bevor
Geld ausgegeben wird.

### 03 – `terraform_plan.png` (muss neu gemacht werden)
**Zeigt aktuell:** Nur den mittleren Teil des Plans (Elastic IPs). **Die wichtige
Zeile fehlt:** `Plan: 24 to add, 0 to change, 0 to destroy.`

**Neu machen mit:**
```bash
terraform plan 2>&1 | tail -20
```

**Textvorschlag:** Der Plan zeigt, was Terraform anlegen würde: 24 neue
Ressourcen und keine Änderungen an bestehenden. Erst nach diesem Überblick wird
`apply` ausgeführt.

### 04 – `terraform_apply.png` (muss neu gemacht werden)
**Zeigt aktuell:** Den Plan während des Apply. **Es fehlt:** `Apply complete!
Resources: 24 added, 0 changed, 0 destroyed.`

**Neu machen mit:**
```bash
terraform apply 2>&1 | tail -25
```

**Textvorschlag:** `terraform apply` führt den Plan aus und legt VPC, Subnetze,
zwei Instanzen, Load Balancer und Target Group an. Am Ende stehen die Ausgaben
mit der DNS Adresse des Load Balancers.

### 05 – `terraform_output.png`
**Zeigt:** `terraform output` mit `load_balancer_dns` und `website_url`
(Load Balancer `terraform-workshop-3-1037911240.us-east-1.elb.amazonaws.com`).

**Textvorschlag:** Die Outputs geben die DNS Adresse des Load Balancers aus. Die
Variable `website_url` setzt noch `http://` davor, damit man den Link direkt im
Browser öffnen kann. Das ist die Adresse, unter der die Anwendung erreichbar ist
– nicht die IP einer einzelnen Instanz.

### 06a – `browser_helloworld.png`
**Zeigt:** Browser mit der Load Balancer URL und der Überschrift
„Hello World – Server 2".

### 06b – `browser_hello_world_server_1.png`
**Zeigt:** Dieselbe URL, aber „Hello World – Server 1".

**Textvorschlag zu 06a/06b:** Beim mehrfachen Laden derselben URL antwortet
einmal Server 1 und einmal Server 2. Das beweist, dass der Load Balancer die
Anfragen tatsächlich auf beide Instanzen verteilt. Die URL bleibt dabei gleich,
nur der Inhalt wechselt.

**Zusatz – `200.png`:** Terminal mit der Warteschleife, die per `curl` prüft, ob
der Load Balancer schon HTTP 200 liefert. Am Anfang kommt 503, weil Apache erst
nach dem Boot installiert wird. Das Bild zeigt, warum man vor dem Test kurz
warten muss.

### 07 – `target_groups.png` (muss neu gemacht werden)
**Zeigt aktuell:** Nur die Liste der Zielgruppen (eine Zielgruppe,
`terraform-workshop-3-web`, Port 80, Typ Instance).

**Es fehlt:** Der Tab **Ziele/Targets** mit beiden Instanzen und Status
**Healthy**. Dafür in der Liste auf den **Namen** klicken, nicht nur die Zeile
markieren.

**Textvorschlag:** Die Target Group sammelt die Ziele, an die der Load Balancer
weiterleiten darf. Beide Instanzen sind eingetragen und werden vom Health Check
als `healthy` bewertet. Erst dann schickt der Load Balancer Anfragen an sie. Eine
einzige Target Group mit zwei Targets ist hier richtig – nicht eine pro Server.

**Zusatz – `instances.png`:** EC2 Übersicht mit beiden Instanzen
(`Terraform-Workshop-3-Server-1/-2`), Status „Läuft" und 2/2 bestandenen
Statusprüfungen. Die Instanz-IDs können von späteren Läufen abweichen, weil die
Umgebung danach noch einmal über den Workflow neu erstellt wurde.

**Zusatz – `load_balancer.png`:** Load Balancer Übersicht mit
`terraform-workshop-3`, Zustand „Aktiv", Typ `application`, Schema
`Internet-facing`, IPv4.

### 08 – `apply.png`
**Zeigt:** GitHub Actions, Workflow „Terraform Apply", ein erfolgreicher Lauf
(grünes Häkchen), „Manually run by cinnamon0537", Dauer 2m 54s.

**Textvorschlag:** Der Apply Workflow wird nur manuell über `workflow_dispatch`
gestartet. Er prüft die Formatierung, initialisiert das S3 Backend, validiert,
erstellt einen Plan und wendet ihn an. Die AWS Zugangsdaten kommen aus GitHub
Secrets, damit keine Keys im Repo liegen.

### 09 – `destroy.png` / `destroy_requested.png` (muss neu gemacht werden)
**Zeigt aktuell:** `destroy.png` ist nur der Dialog mit dem eingetippten
`DESTROY`, `destroy_requested.png` zeigt den Lauf im Zustand „Queued".

**Es fehlt:** Der **abgeschlossene grüne Lauf**. Der existiert schon:
https://github.com/cinnamon0537/terraform-workshop-3/actions/workflows/destroy.yml
→ auf `Terraform Destroy #1` klicken und die Seite mit grünem Häkchen
screenshotten.

**Textvorschlag:** Der Destroy Workflow löscht die Umgebung wieder. Damit man
nicht versehentlich Ressourcen löscht, muss man beim Start `DESTROY` eintippen;
sonst bricht der Job im ersten Schritt ab. Der S3 Bucket mit dem State bleibt
bestehen, weil er separat angelegt wurde und für den nächsten Lauf gebraucht
wird.

### `create_org.png`
Nicht verwenden. Das ist ein Screenshot vom Versuch, HCP Terraform
(Terraform Cloud) einzurichten. Die Organisation ließ sich nicht anlegen, weil
die Meldung kam, dass damit das Free-Tier-Limit überschritten würde, obwohl
noch keine Organisation existierte. Deshalb läuft der State über S3. Kann gelöscht werden.

## Stand (02.12.2026)

Alle Screenshots sind vorhanden und im PDF eingebaut. Die Umgebung wurde nach
Ablauf der Lab-Session neu aufgebaut, daher weichen Load-Balancer-DNS,
öffentliche IPs und Instanz-IDs zwischen den Bildern ab. Im PDF steht dazu ein
Hinweis am Anfang.

## Hinweise für später

**Lab Session abgelaufen:** Die Learner Lab Credentials gelten nur ein paar
Stunden. Danach antwortet AWS mit `ExpiredToken` oder `AccessDenied` auf die
Policy `voc-cancel-cred`. Die Ressourcen bleiben bestehen, man braucht nur neue
Credentials. Danach auch die drei GitHub Secrets erneuern, sonst schlagen die
Workflows fehl.

**Kosten:** EC2 Instanzen, Load Balancer und öffentliche IPv4 Adressen kosten
Guthaben. Nach den Screenshots `terraform destroy` ausführen, entweder lokal
oder über den Destroy Workflow. Der State Bucket kostet praktisch nichts und
kann bleiben.

**State:** Nicht löschen und nicht ins Repo committen. Er liegt in
`terraform-workshop-3-471846189759` unter `terraform3/terraform.tfstate`.
