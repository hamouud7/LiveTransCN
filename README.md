# ترجملي لايف (LiveTransCN) 🇨🇳 → 🇪🇬

تطبيق **iOS أصلي (Swift / SwiftUI)** لترجمة **اللايفات الصينية لحظة بلحظة** (Douyin / TikTok / Bilibili / Taobao / WeChat / YouTube) إلى **عامية مصرية شبابية حديثة (Gen Z)** بتنقل المعنى الحقيقي و"الڤايب" والإيفيهات — عن طريق **تسجيل الشاشة الرسمي من Apple (ReplayKit)** مع **نافذة ترجمة عائمة (Picture-in-Picture)** تظهر فوق اللايف نفسه!

---

## ✨ أهم المميزات
1. **ترجمة اللايفات عبر Screen Recording (`ReplayKit`)**:
   - يلتقط **صوت التطبيقات فقط** (`.audioApp`) ويتجاهل المايك والفيديو تماماً للحفاظ على الخصوصية والبقاء أقل بكثير من حد الذاكرة (50 MB).
2. **نافذة ترجمة عائمة (`Picture-in-Picture`)**:
   - الترجمة المصرية تظهر عايمة فوق تطبيق اللايف نفسه (وتقدر تحرّكها وتكبرها/تصغرها).
3. **عامية مصرية Gen Z حقيقية**:
   - يفهم سلانج الإنترنت الصيني وميمز اللايفات (`yyds`, `绝绝子`, `破防了`, `内卷`, `躺平`, `社死`, `显眼包`, `老铁`, `家人们`, `321上链接`, `尊嘟假嘟`, `已读乱回`, `松弛感`, `xswl`, `awsl`...) وينقلها بأقرب معنى مصري معاصر.
4. **3 أوضاع تشغيل ذكية**:
   - **Gemini Live ASR + ترجمة فائقة (موصى به)**: يسمع الصيني عبر `gemini-transcribe-live-1` (WebSocket نصي، أرخص وأسرع) ويترجم فوراً بـ `gemini-3.5-flash-lite` مع Pinyin وشرح السلانج.
   - **Gemini Live Direct**: استجابة صوتية-نصية متصلة عبر `gemini-live-1` (مضبوط تلقائياً على `responseModalities: ["AUDIO"]` + `outputAudioTranscription` لتفادي خطأ 1007).
   - **OpenAI Realtime**: بديل جاهز باستخدام `gpt-realtime-2.1-mini`.
5. **مترجم نصوص + قاموس سلانج Gen Z أوفلاين**:
   - الصق أي كومنت أو جملة صيني وهيجيبلك: **المصري Gen Z** + **المعنى الحرفي/الفصحى** + **النطق (Pinyin)** + **شرح الإيفيه الصيني**.
6. **وضع تجربة ديمو مدمج**:
   - جرّب شكل الترجمة والنافذة العائمة فوراً قبل ما تحط أي مفتاح API.
7. **سجل كامل للجلسات + مشاركة وتصدير `.txt`**.

---

## 🛠️ طريقة البناء والتثبيت على الآيفون

### الطريقة الأولى: لو عندك جهاز Mac + Xcode
```bash
# 1. تثبيت XcodeGen
brew install xcodegen

# 2. الدخول لمجلد المشروع وتوليد ملف Xcode
cd LiveTransCN
xcodegen generate

# 3. فتح المشروع
open LiveTransCN.xcodeproj
```
بعد ما يفتح Xcode:
1. اختار الـ **Signing Team** بتاعك في **الـ Target الرئيسي (`LiveTransCN`)** وفي **`BroadcastExtension`**.
2. تأكد إن **App Group** (`group.com.livetranscn.shared`) متفعّل في الاثنين (أو غيّره لاسم موحّد في `AppConstants.swift` وملفي `.entitlements`).
3. وصّل الآيفون واضغط **Run ▶**.

---

### الطريقة التانية: لو **معندكش** Mac (GitHub Actions)
المشروع جاهز فيه ملف `.github/workflows/ios-build.yml`:
1. ارفع مجلد `LiveTransCN` على Repository في GitHub.
2. ادخل تبويب **Actions** → اختار **Build iOS IPA (Unsigned)** → **Run workflow**.
3. بعد ما يخلص (حوالي 3-5 دقائق)، نزّل ملف **`LiveTransCN-unsigned.ipa`**.
4. ثبّته على آيفونك عن طريق **Sideloadly** أو **AltStore** أو **TrollStore**.

> ⚠️ ملاحظة مهمة مع الـ Sideloading المجاني:
> لو استخدمت حساب Apple ID مجاني لتوقيع التطبيق بـ AltStore/Sideloadly، تأكد إن الأداة بتحافظ على **App Groups** بين التطبيق الرئيسي والـ `BroadcastExtension` عشان الترجمة تتنقل بينهم لحظياً.

---

## 🔑 إعداد مفتاح الـ API
1. افتح [Google AI Studio](https://aistudio.google.com/apikey) واعمل مفتاح **Gemini API** (ملاحظة: `gemini-transcribe-live-1` متاح على الفري والمدفوع، أما `gemini-live-1` فيحتاج حساب مدفوع).
2. أو استخدم مفتاح **OpenAI API** من Settings.
3. افتح تبويب **الإعدادات** في التطبيق وحط المفتاح ودوس **حفظ**.

---

## 📺 إزاي تستخدمه مع أي لايف صيني؟
1. افتح تطبيق **ترجملي لايف** واضغط **«افتح نافذة عائمة»** (PiP).
2. اضغط زرار **«بث الشاشة»** واختار **`ترجملي لايف - بث`** ثم **Start Broadcast**.
   - *(المايك متوقف تلقائياً — التطبيق هيسمع صوت اللايف نفسه بس!)*
3. اخرج وافتح **Douyin / TikTok / Bilibili / WeChat / Taobao**.
4. هتلاقي الترجمة بالمصري Gen Z شغالة وعايمة فوق الفيديو لحظة بلحظة!

---

## 🧱 هيكل المشروع
```text
LiveTransCN/
├── project.yml                         # تعريف المشروع لـ XcodeGen
├── .github/workflows/ios-build.yml     # بناء ملف IPA بدون Mac
├── Shared/
│   ├── AppConstants.swift              # App Group وDarwin notifications وأسماء الموديلات
│   ├── Models.swift                    # كل الـ models (Settings, TranscriptSegment, SlangEntry)
│   ├── TranslationPrompts.swift        # برومبت المصري العامي والـ Gen Z المخصص للايفات
│   ├── SharedStore.swift               # App Group + Keychain sharing بين التطبيق والـ Extension
│   ├── TranslationService.swift        # مترجم REST سريع (Gemini / OpenAI)
│   └── SlangDictionary.swift           # قاموس سلانج صيني-مصري أوفلاين
├── BroadcastExtension/
│   ├── PCMConverter.swift              # محوّل صوت خفيف 16kHz/24kHz PCM + كاشف سكوت (VAD)
│   ├── LiveStreamClient.swift          # WebSocket streaming لكل الأوضاع الـ 3
│   └── SampleHandler.swift             # استقبال .audioApp فقط من ReplayKit
└── LiveTransCN/
    ├── PiP/
    │   ├── SubtitleFrameRenderer.swift # رسم الترجمة العربية RTL على فيديو PiP
    │   └── PiPSubtitleController.swift # إدارة النافذة العائمة وبقائها شغالة في الخلفية
    ├── Components/
    │   └── BroadcastPickerRepresentable.swift
    ├── Views/
    │   ├── ContentView.swift
    │   ├── LiveView.swift
    │   ├── TextTranslatorView.swift
    │   ├── HistoryView.swift
    │   └── SettingsView.swift
    ├── LiveSessionViewModel.swift
    └── LiveTransCNApp.swift
```
