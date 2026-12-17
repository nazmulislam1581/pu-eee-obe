# PU EEE - OBE Attainment System

Prime University, EEE Department er CO/PO attainment system.
**Flutter Web + PHP API + MySQL (cPanel)** diye banano. Live address: **https://batscompany.com/obe**

(Ager Firebase version soriye deya hoyeche: ekhon sob data tomar cPanel er MySQL database e thake.)

---

## 1. Ekbar setup (cPanel, batscompany.com/obe)

### 1.1 Database toiri
cPanel > **MySQL Databases**:
1. **Create New Database**: naam `obe` dao -> full naam hobe `batscompany_obe`.
2. **Add New User**: username `obe` -> full naam `batscompany_obe`, ekta shokto password dao (password ta kothao likhe rakho, 1.3 e lagbe).
3. **Add User To Database**: user `batscompany_obe` -> database `batscompany_obe` -> **ALL PRIVILEGES** -> Make Changes.

### 1.2 Website upload
GitHub repo > **Releases > cpanel-latest** theke `obe-cpanel.zip` download koro.
cPanel > **File Manager** > `public_html` e `obe` folder banao -> oi folder e zip upload -> **Extract**.

(Automatic upload chaile: repo **Settings > Secrets and variables > Actions** e secret `FTP_SERVER`, `FTP_USERNAME`, `FTP_PASSWORD` ar variable `FTP_SERVER_DIR` (jemon `./public_html/obe/`) dao. Tarpor protita push e site nije update hoy. Server er `api/config.php` kokhono chhuye na.)

### 1.3 Install page
Browser e kholo: **https://batscompany.com/obe/api/install.php**
- Database name: `batscompany_obe`, Database user: `batscompany_obe`, Database password: 1.1 e deya password.
- Admin name, admin email, admin password (minimum 8 character): eta diye tumi prothom admin hisebe sign in korbe.
- **Set up** chapo. Table toiri hobe ar `api/config.php` lekha hobe. Setup shesh hole oi page ar kichu bodlate pare na.

Ekhon **https://batscompany.com/obe** e admin email/password diye Sign in koro.

### 1.4 App e prothom bar
1. **Courses** -> **Import curriculum** (92 ta course ashbe).
2. **Settings** -> **Add semester** (jemon `Spring 2027`) -> active hobe. Threshold (60%), level (50/60/80%) ar PO target (2.0) dorkar hole bodlao.
3. **Staff** -> protita teacher er email, naam add koro. Teacher site e **Register** kore, email e asha link e click kore verify korbe. Email na ashle Staff page e **Verify** button ache.
4. **Batches** -> batch toiri kore student list dao.
5. **Offerings** -> **Bulk create by Level-Term** ba **New offering** -> teacher, batch, section assign koro.

> Email pathano hoy server er `mail()` diye. Spam folder dekhte bolo. Na ashle admin Staff page theke **Verify** chapte pare.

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
| `test/engine_test.dart` | 92 ta Excel workbook er CO/PO result app er engine er sathe hubohu mile |
| `test/batch_test.dart`, `test/report_output_test.dart` | batch-wise hishab, PDF / Excel report |
| PHP lint | `api/*.php` e syntax error nai |
| `tests/api/api.test.mjs` | Asol MySQL e ar SQLite e API permission test: staff list e na thakle register hoy na, verify chhara login hoy na, teacher onner course dekhte/bodlate pare na, submit er por lock, batch shudhu admin bodlay |
| `tests/e2e/smoke.mjs` | Sample data diye browser e app chalay, admin ar teacher hisebe screenshot ney |
| `flutter build web` | website build hoy, `obe-cpanel.zip` toiri hoy |

Protita run er log, screenshot ar sample report `ci-results` branch e thake.

## 5. Security
- Shudhu `staff` list e thaka, email-verified account dhukte pare. Password hash kora thake, login 30 din chole.
- Teacher shudhu tar nijer assigned course dekhe, ar shudhu draft thakle students/marks bodlate pare.
- Admin sob dekhe ar bodlate pare. Niyom gula [`api/index.php`](api/index.php) e.
- Database password shudhu server er `api/config.php` e thake (GitHub e jay na).

## 6. Folder
| Path | Ki |
|---|---|
| `lib/engine/obe_engine.dart` | CO/PO calculation (pure Dart) |
| `lib/models.dart`, `lib/services/db.dart`, `lib/services/api.dart` | data ar server er sathe jogajog |
| `lib/services/pdf_reports.dart` | A4 PDF report |
| `lib/services/excel_io.dart` | Excel import / export |
| `lib/ui/` | screens (login, teacher, admin) |
| `api/` | PHP API (`index.php`, `lib.php`) ar `install.php` |
| `assets/curriculum.json` | PU EEE OBE curriculum (Jan 2024): 92 course |
| `.github/workflows/ci.yml` | build + test + cPanel deploy |
