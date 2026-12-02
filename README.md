# Terraform Workshop 3 – EC2 + Load Balancer

GitHub Repository: **https://github.com/cinnamon0537/terraform-workshop-3**

## Was in diesem Workshop gebaut wird

Wir bauen auf dem Setup aus Workshop 2 auf und erweitern es um zwei Dinge:

- **Mehr als eine Instanz:** `count = 2` erstellt zwei Ubuntu Server mit Apache.
  Die zweite Instanz ist der Beweis, dass der Load Balancer wirklich verteilt.
- **Ein Application Load Balancer:** er nimmt HTTP auf Port 80 an und leitet die
  Anfragen an die beiden Instanzen weiter. Die Instanzen selbst sind von außen
  nur über den Load Balancer erreichbar.
- **Output der DNS Adresse:** `load_balancer_dns` und `website_url` geben die
  Adresse aus, die man im Browser öffnet.
- **Zwei manuelle GitHub Workflows:** einer erstellt die Infrastruktur,
  einer löscht sie wieder.

Ordner:

```
.
├── .github/workflows/apply.yml     # Workflow zum Erstellen (manuell)
├── .github/workflows/destroy.yml   # Workflow zum Löschen (manuell)
├── code/                           # Terraform Konfiguration Workshop 3
│   ├── main.tf
│   ├── .terraform.lock.hcl         # Provider Versionen, gehört ins Repo
│   └── .gitignore
├── workshop_1/                     # Workshop 1: EC2 im Default-VPC
├── workshop_2/                     # Workshop 2: eigenes VPC, ENI, Elastic IP
└── screenshots/                    # Bilder für die Abgabe
```

## Weitere Workshops

Im GitHub-Repository liegen auch die ersten beiden Workshops:

- `workshop_1/main.tf` – EC2-Instanz im Default-VPC mit Security Group und User-Data
- `workshop_2/main.tf` – eigenes VPC mit Subnetz, Netzwerkkarte und Elastic IP

Die zugehörigen PDFs liegen jeweils im gleichen Ordner.

## Warum brauchen wir Terraform Cloud oder ein anderes Backend bei CI/CD?

Terraform merkt sich im **State**, welche echten AWS Ressourcen zu welcher
Konfiguration gehören. Ohne State kann Terraform nicht sagen, ob eine Instanz
schon existiert oder neu erstellt werden muss.

Bei CI/CD ist das ein Problem, weil jeder Workflow Lauf auf einem **frischen
Runner** startet. Eine lokale `terraform.tfstate` Datei aus meinem Notebook ist
dort nicht vorhanden. Nach dem Lauf wird der Runner gelöscht, also wäre auch der
neu geschriebene State wieder weg. Beim nächsten Lauf würde Terraform glauben,
nichts existiert, und alles doppelt anlegen. Der Destroy Workflow wüsste
umgekehrt gar nicht, was er löschen soll.

Deshalb brauchen wir einen **Remote Backend**, also einen Speicher außerhalb des
Runners:

- **Terraform Cloud / HCP Terraform:** verwaltet den State, zeigt Runs und
  Pläne im Web und kann den State sperren.
- **S3 Bucket (unsere Variante):** der State liegt als Datei in S3, alle Läufe
  lesen und schreiben denselben Stand. Mit `use_lockfile = true` legt Terraform
  beim Arbeiten eine Lock Datei an, damit nicht zwei Läufe gleichzeitig den
  State kaputt schreiben. Versionierung im Bucket erlaubt es, einen alten Stand
  zurückzuholen.

Wichtig: Der State enthält interne IDs und teilweise sensible Werte. Er gehört
deshalb nicht ins Git Repo, sondern in den Bucket. Die Zugangsdaten kommen in
GitHub aus Secrets und werden nie committet.

Warum wir **S3 statt HCP Terraform** nehmen: Die Einrichtung von HCP Terraform
scheiterte schon beim Anlegen der Organisation. Es kam die Meldung, dass damit
das Limit des Free Tier überschritten würde, obwohl noch keine Organisation
existierte. Dasselbe Problem ist auch bei anderen Nutzern aufgetreten. Ein
S3-Bucket ist im Lab erlaubt, kostet fast nichts und
erfüllt denselben Zweck (gemeinsamer, dauerhafter State).

## 1. AWS Academy Lab vorbereiten

1. Im Lab **Start Lab** klicken und warten, bis der Punkt grün ist.
2. Auf **AWS Details → AWS CLI** klicken. Dort stehen
   `aws_access_key_id`, `aws_secret_access_key` und `aws_session_token`.
3. Diese drei Werte in `~/.aws/credentials` eintragen. Der komplette Block
   wird ersetzt, auch `aws_session_token`, sonst kommt
   `InvalidClientTokenId`:

```ini
[default]
aws_access_key_id = ...
aws_secret_access_key = ...
aws_session_token = ...
```

Prüfen:

```bash
aws sts get-caller-identity
```

Die Zugangsdaten laufen nach ein paar Stunden ab. Bei `ExpiredToken` einfach
neu aus dem Lab kopieren und danach auch die GitHub Secrets erneuern.

**Wichtig:** Die Werte niemals in eine Datei im Repo oder in einen Screenshot
schreiben. Im Terminal vor dem Screenshot ggf. die Ausgabe von
`cat ~/.aws/credentials` schließen.

## 2. S3 Bucket für den State anlegen (einmalig)

Der Bucket wird absichtlich **nicht** von Terraform verwaltet, damit der
Destroy Workflow ihn nicht mitlöscht. Der Name muss weltweit eindeutig sein,
deshalb ersetzen wir ihn durch einen eigenen:

```bash
export TF_STATE_BUCKET="dein-name-terraform-workshop-3-$RANDOM"

aws s3api create-bucket --bucket "$TF_STATE_BUCKET" --region us-east-1
aws s3api put-bucket-versioning --bucket "$TF_STATE_BUCKET" \
  --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket "$TF_STATE_BUCKET" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-encryption --bucket "$TF_STATE_BUCKET" \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'

# Namen notieren, wird lokal und in GitHub gebraucht
echo "$TF_STATE_BUCKET"
```

## 3. Lokal ausführen (Screenshots 1–4)

Im Ordner `terraform3/code`:

```bash
cd terraform3/code
terraform init -backend-config="bucket=$TF_STATE_BUCKET"
terraform fmt -check
terraform validate
terraform plan
terraform apply
```

Was dabei passiert und was auf den Screenshot gehört:

| Screenshot | Was man sehen soll |
| --- | --- |
| `01_init.png` | `Terraform has been successfully initialized!` und der S3 Backend Hinweis |
| `02_validate.png` | `Success! The configuration is valid.` |
| `03_plan.png` | Plan Übersicht und die Zeile `Plan: 24 to add, 0 to change, 0 to destroy.` |
| `04_apply.png` | `Apply complete!` mit der Ressourcen Anzahl und den Outputs |

Die genaue Anzahl kann leicht abweichen, wichtig ist `Apply complete!`.

Danach die Adresse ausgeben:

```bash
terraform output
terraform output -raw website_url
```

Screenshot `05_output.png` mit `load_balancer_dns` und `website_url`.

## 4. Webseite und Target Group prüfen (Screenshots 6–7)

Nach dem Apply startet Apache auf den Instanzen. Das dauert etwa 1–2 Minuten,
der Load Balancer liefert am Anfang noch **503 Service Unavailable**. Das ist
normal, weil der Health Check erst nach dem Boot grün wird.

```bash
URL=$(terraform output -raw website_url)

# warten bis die Health Checks grün sind
for i in {1..30}; do
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$URL")
  echo "$i: $code"
  [ "$code" = "200" ] && break
  sleep 15
done

# mehrfach laden, damit beide Server antworten
for i in {1..10}; do curl -s --max-time 10 "$URL"; echo; done
```

- `06_website.png`: Browser mit der Load Balancer URL, Überschrift
  `Hello World - Server 1` bzw. `Server 2`. Am besten zweimal laden und beide
  Varianten fotografieren.
- `07_target_group.png`: AWS Console → **EC2 → Target Groups →
  `terraform-workshop-3-web` → Targets**. Beide Instanzen müssen **healthy**
  sein.

## 5. Projekt auf GitHub hochladen

Repo auf GitHub anlegen (ohne README, damit der Push sauber ist). Dann in
`terraform3/` (das ist die Repo Wurzel, **nicht** `code/`):

```bash
cd terraform3
git init -b main
git add .
git status          # prüfen: keine .terraform/, keine tfstate, keine Zugangsdaten
git commit -m "Terraform workshop 3: EC2 instances and load balancer"
git remote add origin https://github.com/DEIN-USER/DEIN-REPO.git
git push -u origin main
```

Den echten Link danach oben im README eintragen und nochmal committen.

Unter **Settings → Secrets and variables → Actions** anlegen:

Secrets (aus der aktuellen Lab Session):
- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- `AWS_SESSION_TOKEN`

Variable (Name vom S3 Bucket):
- `TF_STATE_BUCKET`

`TF_STATE_BUCKET` ist eine Variable und kein Secret, weil der Name nicht
geheim ist. Die AWS Keys sind Secrets, weil sie Zugriff auf den Account geben.

## 6. Workflows starten (Screenshots 8–9)

Beide Workflows haben nur `workflow_dispatch`, starten also **nur manuell**.
Das ist Absicht: ein Push soll keine AWS Kosten auslösen.

**Apply:** Actions → *Terraform Apply* → *Run workflow* → Branch `main` → Start.
Der Workflow macht `fmt`, `init`, `validate`, `plan` und `apply`.
- Screenshot `08_workflow_apply.png`: grüner Lauf mit `Apply complete!`

**Destroy:** Actions → *Terraform Destroy* → *Run workflow* → ins Feld
`DESTROY` eintippen → Start. Bei falscher Eingabe bricht der Job sofort ab.
- Screenshot `09_workflow_destroy.png`: grüner Lauf mit `Destroy complete!`

Beide Workflows benutzen dieselbe Concurrency Gruppe. Apply und Destroy können
deshalb nicht gleichzeitig auf den State zugreifen.

## Screenshot Checkliste

- [ ] 01 init erfolgreich
- [ ] 02 validate erfolgreich
- [ ] 03 plan Übersicht
- [ ] 04 apply complete
- [ ] 05 terraform output mit Load Balancer DNS
- [ ] 06 Webseite über die Load Balancer URL (möglichst beide Server)
- [ ] 07 beide Instanzen healthy in der Target Group
- [ ] 08 Apply Workflow grün
- [ ] 09 Destroy Workflow grün

Wichtig für die Reihenfolge: wenn die Screenshots von der Webseite und der
Target Group schon gemacht sind, kann man lokal `terraform destroy` ausführen.
Danach erstellt der Apply Workflow die Umgebung frisch (im Log steht dann
`24 added`), und der Destroy Workflow löscht sie wieder. So zeigen beide
Workflow Screenshots echte Änderungen.

## Aufräumen

EC2 Instanzen, Load Balancer und öffentliche IPv4 Adressen kosten Guthaben.
Nach dem Testen **Destroy** ausführen, entweder lokal oder über den Workflow:

```bash
cd terraform3/code
terraform destroy
```

Der S3 Bucket bleibt bestehen und kann für einen neuen Lauf weiterverwendet
werden. Wenn man ihn wirklich nicht mehr braucht:

```bash
aws s3 rm "s3://$TF_STATE_BUCKET" --recursive
aws s3api delete-bucket --bucket "$TF_STATE_BUCKET" --region us-east-1
```

## Wenn etwas nicht klappt

- **`InvalidClientTokenId` / `ExpiredToken`:** Lab Session abgelaufen.
  Neue Credentials in `~/.aws/credentials` **und** in den GitHub Secrets.
- **`Error creating Load Balancer: ... service-linked role`:** Im Lab fehlt die
  ELB Service Role. Einmal in der Console einen Load Balancer anlegen und
  wieder löschen, oder im Lab den Support kontaktieren. Meist ist die Rolle
  aber schon vorhanden.
- **`AddressLimitExceeded`:** Es sind noch Elastic IPs aus Workshop 1/2
  übrig. In der Console unter EC2 → Elastic IPs nicht benutzte Adressen
  freigeben.
- **Load Balancer zeigt 503:** Health Check noch nicht grün. Ein paar Minuten
  warten, dann `07_target_group.png` erneut prüfen.
- **`terraform fmt -check` im Workflow rot:** lokal `terraform fmt -recursive`
  ausführen, committen und neu pushen.
- **Webseite zeigt alten Inhalt:** `user_data` läuft nur beim ersten Boot.
  Nach Änderungen an `user_data` die Instanzen neu erstellen
  (`terraform apply -replace=aws_instance.web[0]`).

## Abgabe

Für die finale Abgabe zusätzlich die Dateien und Screenshots aus Workshop 1
(`INFC/terraform1`) und Workshop 2 (`INFC/terraform2`) beilegen. Falls die
Abgabe ein PDF verlangt, die Screenshots mit kurzen Beschreibungen in ein PDF
zusammenfassen.
