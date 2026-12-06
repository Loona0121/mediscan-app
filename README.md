
# MediScan: An AI-Based Pharmacy Expiry Monitoring System

MediScan is an AI-powered pharmacy expiry monitoring system designed to help pharmacies efficiently track product expiration dates, manage inventory, and reduce the risk of selling expired products.

The system uses Optical Character Recognition (OCR), barcode scanning, and AI-assisted date extraction to simplify the process of recording product information and monitoring expiration dates. It provides a centralized inventory accessible through mobile and web platforms.

## Project objectives

1. Automate the reading and recording of product expiry dates.
2. Reduce manual shelf checking and data encoding.
3. Help pharmacy staff identify products approaching expiry.
4. Improve monitoring through automatic alerts and reports.
5. Give pharmacies one accessible, shared inventory system.

## Features

### 1. AI-Powered Product Scanning
- Scan product barcodes to retrieve product information.
- Extract text from product labels using Google ML Kit Text Recognition.
- Automatically detect expiration dates using regular expression-based date parsing.
- Use Google Gemini 3 Flash as an AI-assisted fallback when OCR results have low confidence.
- Allow users to review and verify extracted information before saving.

### 2. Inventory Management
- Add products through scanning or manual entry.
- View and search recorded inventory.
- Organize products based on expiration status.
- Monitor individual product batches or lots.
- View product details and expiration dates.

### 3. Expiration Monitoring
- Categorize inventory into:
  - **Safe** – Products that are not yet near expiration.
  - **Expiring Soon** – Products approaching their expiration dates.
  - **Expired** – Products that have passed their expiration dates.
- Automatically monitor expiration dates.
- Provide expiration forecasts for 30 days, 3 months, and 6 months.

### 4. Notifications and Alerts
- In-app notifications and push notifications for expiration-related updates.
- Email notifications for managers.
- Alerts to help pharmacy personnel prioritize products approaching expiration.

### 5. Reports and Dashboard
- Dashboard displaying inventory summaries.
- Monitor safe, expiring soon, and expired products.
- Generate inventory reports in PDF and CSV formats.

### 6. User and Access Management
- **Manager:** Manage pharmacy inventory, edit and delete products, archive and restore products, and manage staff accounts.
- **Staff:** Scan products using the mobile application, view and search inventory, and manually add products through the web application.
- Staff accounts are created through manager invitations.

### 7. Archive Management
- Archive products without permanently deleting their records.
- View archived inventory.
- Restore previously archived products.

## User Roles

| Role | Access and Responsibilities |
|---|---|
| Manager | Dashboard, inventory management, scanning, staff management, archive management, reports, and settings |
| Staff | Product scanning, inventory viewing, searching, and manual product entry |


## System Architecture

MediScan consists of a mobile application and a web application connected to a shared backend.

- **Mobile Application:** Handles barcode scanning, product label scanning, OCR processing, and AI-assisted expiration date extraction.
- **Web Application:** Provides inventory viewing, searching, manual product entry, and management functionalities.
- **Supabase:** Handles database management, authentication, storage, and backend services.
- **Google ML Kit and Gemini:** Support automated product information extraction and expiration date recognition.

## Technology stack

| Component | Technology |
|---|---|
| Mobile and web app | Flutter and Dart |
| Backend, database, storage | Supabase |
| Authentication | Supabase Authentication |
| Barcode scanning | Google ML Kit Barcode Scanning (`mobile_scanner`) |
| Text recognition (OCR) | Google ML Kit Text Recognition v2 |
| AI-assisted extraction | Google Gemini 3 Flash |
| Date extraction | Regular expressions |
| Push notifications | Firebase Cloud Messaging |
| Email alerts | Resend, scheduled with Supabase `pg_cron` |

## Project structure

```
lib/                       App source code (screens, services, widgets, models, utils)
supabase/functions/        Edge Functions: expiry-alerts, invite-staff, delete-staff, rehost-product-image
android/ ios/ web/ ...     Platform folders
assets/                    Images, icons, fonts and animations
```

## Getting started

### Requirements
- Flutter SDK (includes Dart) and Git
- Android Studio or Visual Studio Code
- A Supabase project
- A Google Gemini API key
- A Serper API key (used for product image search)
- A Firebase project, if you want push notifications

### Installation

1. Clone the repository and open the folder:
   ```bash
   git clone https://github.com/Loona0121/mediscan-app.git
   cd mediscan-app
   ```

2. Install the dependencies:
   ```bash
   flutter pub get
   ```

3. Create a file named `env.json` in the project root. It is ignored by Git, so your keys are never uploaded:
   ```json
   {
     "SUPABASE_URL": "your-supabase-url",
     "SUPABASE_ANON_KEY": "your-supabase-anon-key",
     "GEMINI_API_KEY": "your-gemini-key",
     "SERPER_API_KEY": "your-serper-key"
   }
   ```

4. For Android push notifications, place your Firebase `google-services.json` in `android/app/`. This file is also ignored by Git.

5. Run the app:
   ```bash
   flutter run --dart-define-from-file=env.json
   ```
   For the web version:
   ```bash
   flutter run -d chrome --dart-define-from-file=env.json
   ```

### Expiry alert function

The `expiry-alerts` function runs daily. Before deploying it, set these secrets in Supabase: `RESEND_API_KEY` and `CRON_SECRET`. `ALERT_FROM_EMAIL` is optional. Add `?dry=1` to the request to test it without sending any emails.
