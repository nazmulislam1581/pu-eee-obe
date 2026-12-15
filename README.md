# PU EEE OBE Attainment System

Prime University, Department of EEE er jonno OBE (Outcome-Based Education) CO/PO attainment web application.
**Flutter Web + Firebase** (Authentication + Cloud Firestore + Hosting) diye banano. Firebase er **free (Spark) plan** e cholbe.

- Teacher ra login kore nijer course er student list, question setup (marks, CO, Bloom level) ar marks dey, tarpor **Submit** kore.
- System department er Excel workbook er **same method** e CO attainment ar Course PO attainment calculate kore.
- Admin dashboard e semester-wise **Program PO attainment**, Level-Term breakdown, ar protita course er status dekha jay.
- Course report ar program report **A4 PDF** (protita page e "Page x of y") ar **Excel** e download kora jay.
- Curriculum (92 ta course, COs, CO-PO mapping) app er moddhe deya ache: admin ekta button chaplei import hoy.

---

## 1. Ekbar-er setup (admin / IT)

### 1.1 Firebase project
1. <https://console.firebase.google.com> e jao -> **Add project** -> naam dao (jemon `pu-eee-obe`). Google Analytics lagbe na.
2. **Build > Authentication > Get started > Sign-in method** -> **Email/Password** enable koro.
3. **Build > Firestore Database > Create database** -> location `asia-south1` (Mumbai) -> **production mode**.
4. **Firestore > Rules** tab e ei repo er [`firestore.rules`](firestore.rules) file er purota lekha paste kore **Publish** koro.
5. **Project settings (gear icon) > General > Your apps > Web (`</>`)** -> app register koro (naam `obe-web`), "Firebase Hosting" tick dite paro.

### 1.2 Prothom admin toiri
Staff list khali thakle keu dhukte parbe na, tai prothom admin ke hate add korte hoy:
1. **Firestore > Start collection** -> Collection ID: `staff`
2. Document ID: **tomar email, choto hater (lowercase)**, jemon `nazmul@primeuniversity.edu.bd`
3. Fields:
   - `name` (string): tomar naam
   - `role` (string): `admin`
   - `active` (boolean): `true`
4. Save.

### 1.3 Website deploy (GitHub Actions diye, automatic)
Ei repo te push korlei GitHub Actions app ta build ar test kore. Deploy o automatic korte:
1. Firebase console -> **Project settings > Service accounts > Generate new private key** -> JSON file download hobe.
2. GitHub repo -> **Settings > Secrets and variables > Actions**:
   - **Secrets** tab -> New secret: `FIREBASE_SERVICE_ACCOUNT` = JSON file er purota lekha.
   - **Variables** tab -> New variable: `FIREBASE_PROJECT_ID` = tomar project ID (jemon `pu-eee-obe`).
3. **Actions** tab -> "Build, test and deploy" -> **Run workflow**. Shesh hole site paowa jabe:
   `https://<project-id>.web.app`

> Hate deploy korte chaile: [Flutter](https://docs.flutter.dev/get-started/install) ar [Firebase CLI](https://firebase.google.com/docs/cli) install kore
> `flutter build web --release` tarpor `firebase deploy --project <project-id>` (eta rules o deploy kore).

### 1.4 App e prothom bar
1. Site khule **Register** -> 1.2 e deya email + notun password -> email e asha **verification link** e click -> "I have verified".
2. **Courses** -> **Import curriculum** (92 ta course ashbe).
3. **Settings** -> **Add semester** (jemon `Spring 2027`) -> active hobe. Threshold (60%), level (50/60/80%) ar PO target (2.0) dorkar hole bodlao.
4. **Staff** -> protita teacher er email, naam add koro.
5. **Offerings** -> **Bulk create by Level-Term** (section A, B ...) ba **New offering** -> protita offering e teacher assign koro.

---

## 2. Teacher er kaj

1. Site e **Register** (admin je email add koreche shei email diye) -> email verify -> Sign in.
2. "My courses" e assigned course gula dekhabe. Course e click koro.
3. **Students** tab: Excel theke *Student ID* ar *Name* column copy kore **Paste from Excel**, ba .xlsx/.csv import.
4. **Questions & Marks** tab: protita assessment (CT, Assignment, Mid, Final / Lab Performance, Quiz, Viva) er jonno:
   - question gula set koro: full marks, kon CO, Bloom level (ekta suggested plan age theke deya thake, bodlano jay);
   - marks dao: sorasori type, **Paste from Excel**, ba **Excel template** download -> fill -> **Upload filled template**.
5. **Results** tab e CO / PO attainment dekho.
6. **Overview** -> **Submit**. Submit er por edit kora jabe na (admin "Return to teacher" korle abar jabe).
7. Report menu (upore) theke **PDF report (A4)** course file er jonno download / print.

App protiti 60 second e nije save kore; upore **Save** button o ache.

---

## 3. Calculation (Excel workbook er moto)

- Protita assessment e protita CO er *allocated marks* = oi CO er question gular full marks er jogfol.
- Ekjon student CO "reach" kore jodi oi CO te paowa marks >= allocated x **threshold %** (default 60%).
- Assessment e CO er level: reach kora student er % >= 80% -> **3**, >= 60% -> **2**, >= 50% -> **1**, na hole 0.
- **CO attainment** = level gular jogfol / joto assessment oi CO assess kore (3 decimal).
- **Course PO attainment** = PO te map kora CO gular (mapping/3 x CO attainment) er gor.
- **Program PO attainment** = submitted/approved course gular PO attainment er gor (shathe credit-weighted).

`test/engine_test.dart` 92 ta Excel workbook er result er sathe calculation engine milay: protita push e GitHub Actions eta check kore.

---

## 4. Automatic tests (protita push e GitHub Actions)
| Check | Ki dekhe |
|---|---|
| `flutter analyze` | code e error / warning nai |
| `test/engine_test.dart` | 92 ta Excel workbook er CO/PO result ar program PO result app er engine er sathe hubohu mile |
| `test/report_output_test.dart` | PDF report, Excel export toiri hoy; Excel marks template upload korle sob marks thik moto fire ashe |
| `tests/rules/rules.test.js` | Firebase emulator e 17 ta security rule test (teacher onner course dekhte/bodlate pare na, submit er por lock, ityadi) |
| `tests/e2e/smoke.mjs` | Emulator e sample data diye browser e app chalay, admin ar teacher hisebe screenshot ney |
| `flutter build web` | website build hoy |

Protita run er log, screenshot ar sample report `ci-results` branch e thake.

## 5. Security
- Shudhu `staff` list e thaka, email-verified account dhukte pare.
- Teacher shudhu tar nijer assigned course dekhe, ar shudhu draft thakle students/marks bodlate pare.
- Admin sob dekhe ar bodlate pare. Rules: [`firestore.rules`](firestore.rules).

## 6. Folder
| Path | Ki |
|---|---|
| `lib/engine/obe_engine.dart` | CO/PO calculation (pure Dart) |
| `lib/models.dart`, `lib/services/db.dart` | Firestore data |
| `lib/services/pdf_reports.dart` | A4 PDF report |
| `lib/services/excel_io.dart` | Excel import / export |
| `lib/ui/` | screens (login, teacher, admin) |
| `assets/curriculum.json` | PU EEE OBE curriculum (Jan 2024): 92 course |
| `firestore.rules` | security rules |
| `.github/workflows/ci.yml` | build + test + deploy |
