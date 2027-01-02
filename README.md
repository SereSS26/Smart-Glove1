# Smart Glove

A sensor glove and an app for people living with Parkinson's and for their doctors, in eight languages. Patients follow the tremor of their hand and voice, take their medicines on time, ask for what they need by voice and keep a history. Doctors see how the patients who shared their code are doing, and export PDF and CSV reports.

[**Open the app**](https://seress26.github.io/Smart-Glove1/) · [**Watch the film**](https://seress26.github.io/Smart-Glove1/media/manusa-demo.mp4) (40 seconds, with sound) · [Android versions](https://github.com/SereSS26/Smart-Glove1/releases) · [Română](README.ro.md)

[![Watch the Smart Glove film: the glove reads how the thumb and the index finger bend, the phone shows the hand live, and the doctor follows the patient on a tablet](docs/media/smart-glove-preview.webp)](https://seress26.github.io/Smart-Glove1/media/manusa-demo.mp4)

The film shows the real app with simulated data. The glove and the phone in it are 3D drawings; the phone has the size of an iPhone 18 Pro Max.

## What it looks like

![Eight phone screens. Summary: one sentence about now, then a card for the tremor, one for today's doses and one for the voice. Tremor: a large green hand with the index 14 out of 100 in the palm, where the thumb and the index finger fill up as they bend. Doses today: a ring with 1 of 4 taken and the day's schedule. History: the weekly average, the change since last week and a bar for each day. Browse: search, quick log and the pinned pages. The assistant: what you can say or press. Summary and History again, in the dark theme.](docs/media/screens-phone.jpg)

![The doctor's side and the tablet. The patient list, with the reason each one needs attention; the list next to the page of the chosen patient; the live tremor page on a tablet, with a side menu; a patient's 30-day summary, with the episodes to watch.](docs/media/screens-doctor-tablet.jpg)

The screen says one thing at a time: a drawing, the conclusion in words, then the numbers. You can touch any chart to read its values, or go through it with a screen reader. The app uses the Inter typeface and large touch targets, text can grow to 200 %, and there is a light and a dark theme.

## Try it without an account

**[Open Smart Glove in the browser](https://seress26.github.io/Smart-Glove1/)**. On the sign-in page, choose **Patient** or **Medical staff**, then press **See a patient example** or **See a doctor example**. The examples run only on your device, with made-up data: they ask for no password and send nothing.

- **iPhone**: open the app in Safari, then press **Share → Add to Home Screen → Add**.
- **Android**: use the browser, or install the app if you want reminders and the Bluetooth link with the glove.
- **From a computer**: scan this code with your phone.

<img src="docs/media/descarca-qr.png" width="116" alt="QR code for the Smart Glove web app">

The language button on the sign-in page, or **Settings**, switches between **Romanian, English, French, German, Simplified Chinese, Japanese, Arabic and Hungarian**. Romanian is the default, and Arabic runs from right to left. Medicine names, notes and prescription text always stay as they were written.

## The glove

An ESP32, an MPU6050 motion sensor at the base of the palm and two flex sensors, on the thumb and the index finger. It sends ten readings a second to the phone over Bluetooth and needs no internet. [Wiring and protocol](docs/HARDWARE.md)

The values are for guidance. **Smart Glove is not a medical device.**

## Say what you need

The large microphone button is on every patient tab. One press and one sentence: “I took my morning dose”, “I feel stiff”, “Make the report for my doctor”, “I feel unwell, tell my daughter”. The same things can be typed or pressed.

The assistant repeats what it understood and asks before it marks a dose. A dictated medicine is saved only after you check it on the screen. It gives no advice about doses and sends nothing by itself. Your voice becomes text with the dictation of the phone or the browser, usually through Apple or Google, and only if you agree. [What it understands, what it refuses and how it was tested](docs/ASISTENT.md) (in Romanian)

## Medicines and times

There are four ways to add a medicine, from **Browse → Medications**:

| What you have | What you do |
|---|---|
| A box with a code | Photograph the QR, DataMatrix or bar code. The app checks it and looks it up in a small local catalogue of eight products. |
| A box with a label | Photograph the name and the strength. The app suggests the name and a note; you copy the strength from the label to confirm it. |
| The doctor's prescription | Photograph it or pick a picture. You check every name that was read, and correct what is wrong. |
| Only the name | Type it. |

You then set the schedule your doctor gave you. The code on the box never sets the dose, the times or the stock, and photos are read on the device. Scanning is not a complete national catalogue and does not promise to read handwriting. Reminders at the chosen times work in the installed app; the browser only shows the schedule. [How recognition works](docs/SCAN_RECOGNITION.md) (in Romanian) · [Test code to scan](docs/media/exemplu-scanare.png)

## What each side gets

| Patient | Doctor |
|---|---|
| Live tremor, and how far the thumb and the index finger bend | A patient list with the reason each one needs attention: rising tremor, missed doses, an impact, no data |
| Guided tests: rest, posture, movement, tapping, spiral and voice | Charts over 7, 30 or 90 days, and how doses and tremor go together |
| The medicine schedule and the record of doses | PDF reports with charts, and CSV exports |
| The dose effect: how tremor changes in the hours after a medicine | The same chart, in the patient's page and in the report |
| An appointment page: your questions and what changed since the last visit, on one PDF page | The page the patient brings to the appointment |
| “Are you okay?” after the glove feels an impact | Patients are added only with their own code, typed or scanned |

## Accounts and data

- **Patients** create their own account and get a code. A doctor can follow them only with that code. The patient can stop the access at any time, and the code changes.
- **Medical staff** can create an account, but see no patients until they are verified: with a single-use invitation, or after an administrator approves them.
- These rules are enforced by the database, not by the app. An account can be deleted for good from inside the app.
- The app works without internet and sends what is new when it can. Sign in on another phone, and your medicines, doses, tests and history come from the account. Reminders you made yourself and the emergency contact stay on the phone where you set them.
- Prescription photos are read on the device. The voice recording goes to the server only with the patient's consent, and is not kept.
- Questions for the doctor stay on the phone. The doctor sees them only on the PDF page the patient shows.

## For developers

| Part | Where |
|---|---|
| Flutter app for iOS, Android and web | [Code and local setup](Aplicatie_Mobile/) · [Design guide](Aplicatie_Mobile/DESIGN.md) |
| Supabase database and roles | [Migrations, doctor verification, tests](Aplicatie_Mobile/supabase/README.md) |
| Glove and data protocol | [ESP32 firmware](src/glove.cpp) · [Hardware](docs/HARDWARE.md) |
| Voice analysis | [Server](voice_server/README.md) · [What it measures, and how well](voice_server/EVALUATION.md) |
| Live demo in 3 minutes | [Script and backup plan](docs/SCMUPT_DEMO.md) |
| What comes next | [Roadmap](docs/COMPETITION_ROADMAP.md) |
| Checks, signing and release | [Guide](docs/DEPLOYMENT.md) · [CI results](https://github.com/SereSS26/Smart-Glove1/actions/workflows/verify-and-publish.yml) |

The documents linked here, and the comments in the code, are in Romanian.

A project by Artur, Solo and Alina.
