# ساخت مستقل BamdadDesk برای Windows x64

## ۱. نسخه و ورودی‌ها

سورس مبنا RustDesk 1.5.0 است. commit مبنا `fada664df7a294d1d1a9ca3e7cd3637069122f17` و commit زیرماژول hbb_common برابر `229b904508364c8997aad0fb5af57effac859f60` است. سورس اولیه از ZIP استخراج شده بود و اکنون برای انتشار Git آماده شده است. پس از clone، زیرماژول‌ها را در commit ثبت‌شده دریافت کنید؛ سورس را با نسخهٔ دیگری از زیرماژول مخلوط نکنید.

قبل از تغییر، از کل سورس اختصاصی و تنظیمات خصوصی ساخت نسخهٔ پشتیبان بگیرید؛ فهرست فایل‌ها و مسیرهای تغییرکرده در [گزارش اعتبارسنجی](VALIDATION.md) آمده است. تنظیمات خصوصی را جدا از مخزن Git نگه دارید. پوشهٔ ابزارها `.bamdad-build` و خروجی‌ها `target`، `flutter/build` و `dist` هستند.

## ۲. پیش‌نیازها

روی Windows x64 ابزارهای زیر لازم‌اند. مقدارهای ستون نسخه، محیط ساخت موفق فعلی هستند؛ این جدول ادعای سازگاری با همهٔ نسخه‌های جدیدتر نیست.

| ابزار | نسخه/تنظیم |
|---|---|
| Git | نسخهٔ ویندوز با فرمان git در PATH |
| Rust و Cargo | هر دو stable؛ ساخت فعلی 1.99.0، هدف x86_64-pc-windows-msvc |
| Flutter | 3.24.5، همراه Dart همان SDK |
| Visual Studio Build Tools | 2022، workload مربوط به Desktop development with C++ |
| MSVC | 14.44.35207، ابزارهای x64/x86 |
| Windows SDK | 10.0.26100 |
| LLVM/Clang و CMake | اجزای VS؛ libclang.dll برای bindgen |
| Python | 3.12، venv و pip |
| NASM | 3.01 |
| vcpkg | commit 9e593bb18ea69cc5095e012465dcd675a822ed0d |
| flutter_rust_bridge_codegen | 1.80.1 با feature uuid |
| cargo-expand | 1.0.95 |

لینک‌های اصلی: [Rust](https://rustup.rs/)، [Flutter archive](https://docs.flutter.dev/install/archive)، [Visual Studio Build Tools](https://visualstudio.microsoft.com/downloads/)، [Python](https://www.python.org/downloads/windows/)، [NASM](https://www.nasm.us/)، [vcpkg](https://github.com/microsoft/vcpkg).

اسکریپت `branding/bamdad/environment.ps1` مسیر ابزارهای همین سیستم را تنظیم می‌کند. مسیر Git کش Codex صرفاً یک مسیر جایگزین است؛ Git عادی در PATH نیز کافی است. برای دستگاه تازه ابتدا Git for Windows و Python 3.12 با گزینهٔ Add to PATH را نصب کنید؛ با winget هم می‌توانید نصب کنید:

```powershell
winget install --exact --id Git.Git
winget install --exact --id Python.Python.3.12
```

PowerShell ادمین را ببندید و دوباره باز کنید تا PATH جدید دریافت شود. سپس از ریشهٔ پروژه:

```powershell
.\branding\bamdad\Setup-Windows.ps1
```

این اسکریپت Visual Studio C++/LLVM/CMake، Rust، Flutter، NASM، vcpkg، ابزارهای bridge و وابستگی‌های native را آماده می‌کند. اینترنت و فضای دیسک کافی برای SDKها و target لازم است. اگر VS مناسب را جداگانه نصب کرده‌اید، مسیر آن را در environment.ps1 هماهنگ کنید و `-SkipVisualStudio` بدهید. اسکریپت از نظر syntax بررسی می‌شود؛ اجرای از صفر روی ماشین تازه هنوز تأیید نشده است. reboot درخواستی VS را انجام دهید و سپس اسکریپت را دوباره اجرا کنید.

## ۳. آماده‌سازی سورس و وابستگی‌های native

اگر از Git استفاده می‌کنید، زیرماژول‌ها را دریافت کنید و commit بالا را بررسی کنید:

```powershell
git submodule update --init --recursive
git -C libs/hbb_common rev-parse HEAD
```

در ZIP بدون Git، زیرماژول را از مخزن رسمی `rustdesk/hbb_common` در همان commit داخل `libs/hbb_common` قرار دهید؛ یک لایهٔ اضافی پوشه ایجاد نکنید. فایل `libs/hbb_common/Cargo.toml` باید وجود داشته باشد.

در PowerShell از ریشهٔ پروژه:

```powershell
. .\branding\bamdad\environment.ps1
rustup toolchain install stable
rustup target add x86_64-pc-windows-msvc --toolchain stable
cargo +stable install cargo-expand --version 1.0.95 --locked
cargo +stable install flutter_rust_bridge_codegen --version 1.80.1 --features uuid --locked
& "$env:VCPKG_ROOT/vcpkg.exe" install --classic libvpx libyuv opus aom --triplet x64-windows-static --overlay-ports=res/vcpkg --overlay-triplets=res/vcpkg-triplets
& "$env:VCPKG_ROOT/vcpkg.exe" list --classic
```

ابتدا vcpkg را در commit مشخص‌شده clone و `bootstrap-vcpkg.bat` را اجرا کنید. بعد از ورود به محیط VS، مقدار VCPKG_ROOT را تنظیم کنید؛ VS ممکن است آن را بازنویسی کند. بسته‌های مورد انتظار aom، libvpx، libyuv، opus و libjpeg-turbo هستند.

## ۴. Flutter اختصاصی و تولید bridge

SDK Flutter 3.24.5 باید patch موجود در `.github/patches/flutter_3.24.4_dropdown_menu_enableFilter.diff` را دریافت کند. Windows engine سفارشی پروژهٔ [rustdesk/engine](https://github.com/rustdesk/engine) نیز لازم است؛ دقیقاً مسیرها و نسخهٔ engine تعریف‌شده در workflow ویندوز همین سورس را مبنا قرار دهید. کپی موتور از شاخهٔ متغیر main قابل بازتولید بایت‌به‌بایت نیست؛ برای انتقال به دستگاه دیگر، SDK آمادهٔ این ساخت را آرشیو و SHA256 آن را ثبت کنید تا موتور یکسان بماند.

```powershell
flutter --version
flutter doctor -v
python -m venv .bamdad-build/python
.bamdad-build/python/Scripts/python.exe -m pip install -r libs/portable/requirements.txt
```

مرحلهٔ build خودش `flutter pub get` و تولید bridge را انجام می‌دهد. وجود `RUST_LOG` نامناسب می‌تواند خروجی codegen را خراب کند؛ اسکریپت آن را موقتاً روی info می‌گذارد. Rust و Cargo را از یک toolchain اجرا کنید؛ ترکیب Cargo جدید با RUSTC قدیمی در این پروژه خطای check-cfg ایجاد کرده است.

## ۵. نقشهٔ تغییرات نسخهٔ مستقل فعلی

| فایل | مسئولیت |
|---|---|
| Cargo.toml | feature به نام bamdad |
| src/lib.rs | ثبت ماژول فقط در Windows با feature bamdad |
| src/core_main.rs | فراخوانی configure پیش از UI و سرویس |
| src/bamdad.rs | نام، پیش‌فرض سرورها، حالت هر دو رمز، preset و متن برند |
| src/lang.rs | hook متن قابل‌نمایش فقط در ساخت Bamdad |
| branding/bamdad/build.ps1 | جایگزینی موقت منابع، لینک‌ها و metadata؛ سپس build و بسته‌بندی |
| branding/bamdad/prepare-icon.ps1 | تولید ICO از تصویر برند |

در نسخهٔ مدیریتی، تنظیمات سازمان دیگر داخل فایل قابل انتشار سورس نوشته نمی‌شوند. قبل از build فرمان زیر را اجرا کنید:

```powershell
.\branding\bamdad\Configure-Build.ps1
```

سرور ID، Relay، public key سرور hbbs و رمز ثابت را وارد کنید. اسکریپت hash و salt را در `branding/bamdad/private/build-settings.json` می‌گذارد و build.ps1 آن‌ها را به ورودی کامپایل تبدیل می‌کند. پوشهٔ private در gitignore است؛ آن را منتشر نکنید. رمز پیش‌فرض فعلی سازمان در فایل خصوصی همین دستگاه حفظ شده است. برای تغییرات بعدی همین فرمان را دوباره اجرا کنید.

قالب preset رمز، `00` به‌علاوهٔ Base64 از SHA256 بایت‌های UTF-8 حاصل از اتصال رمز و salt است. در حالت مستقل رمز محلی بر preset اولویت دارد؛ در حالت مدیریت‌شده، سیاست رمز پنل اولویت دارد. تغییر preset ساخت به‌تنهایی به معنای تغییر رمز تمام دستگاه‌های نصب‌شده نیست.

برای تغییر آیکون مدرن، `branding/bamdad/symbol-v2.png` را جایگزین کنید. نسخه‌های اصلی `logo-square.png` و `logo-horizontal.png` محفوظ‌اند؛ horizontal در بسته‌بندی هم استفاده می‌شود. برای تغییر سایت، مقصد BamdadDesk.ir در `build.ps1`، `display_text` و متن‌های پنل در `bamdad-control/static/app.js` را تغییر دهید. شناسه‌های داخلی RustDesk، نام crateها و پروتکل را جست‌وجو/جایگزینی سراسری نکنید.

## ۶. ساخت خروجی

PowerShell را با Run as administrator باز کنید؛ Flutter برای symlink افزونه‌ها به این دسترسی یا Developer Mode مناسب نیاز دارد. از ریشهٔ پروژه:

```powershell
.\branding\bamdad\build.ps1 -CheckOnly
.\branding\bamdad\build.ps1
Get-FileHash .\dist\BamdadDesk\BamdadDesk.exe -Algorithm SHA256
```

خروجی `dist/BamdadDesk/BamdadDesk.exe` یک بستهٔ پرتابل است. DLLها و Flutter assets داخل آن بسته‌بندی می‌شوند. `-ResumePackaging` فقط برای bundle از قبل ساخته‌شده است و تغییرات جدید Rust/Flutter را کامپایل نمی‌کند. هرگز از آن برای تأیید تغییر سورس استفاده نکنید.

اسکریپت فایل‌های upstream را در finally بازمی‌گرداند. در صورت قطع برق یا kill اجباری PowerShell، finally ممکن است اجرا نشود؛ نسخهٔ پشتیبان منابع را نگه دارید. ساخت هم‌زمان از یک checkout انجام ندهید.

## ۷. بررسی پیش از انتشار

1. اجرای `BamdadDesk.exe --version` باید موفق باشد.
2. در VM یا دستگاه آزمایشی، نام و لوگو، زبان‌ها و لینک‌ها را بررسی کنید.
3. دو کلاینت را به سرور آزمایشی متصل کنید؛ رمز ثابت و یک‌بارمصرف را جداگانه امتحان کنید.
4. ارتقای یک نصب قبلی، سرویس Windows و اجرای مجدد پس از reboot را امتحان کنید.
5. LICENSE و مستندات را همراه بسته منتشر کنید؛ SHA256 را از خروجی نهایی بسازید.

ساخت فعلی فاقد امضای Authenticode است و قابلیت hwcodec/vram فعال نشده است. درایور چاپ و درایور نمایشگر مجازی در بسته نیستند؛ DLL کمکی نمایشگر به معنی نصب درایور نیست. روی سیستم کاری دارای اتصال فعال، سرویس را صرفاً برای تست متوقف نکنید.

## رفع خطا

- خطای symlink: کل build را در PowerShell ادمین اجرا کنید؛ ساختن دستی لینک قبل از Flutter کافی نیست.
- خطای libclang: LIBCLANG_PATH باید پوشهٔ حاوی libclang.dll باشد.
- vcpkg بدون package: فرمان list را با --classic اجرا کنید و triplet را بررسی کنید.
- دانلود crates/pub: اتصال و DNS را بررسی کنید؛ mirrorهای فعلی در environment.ps1 و config محلی Cargo قابل تغییرند. lockfile را برای دورزدن شبکه حذف نکنید.
- خطای Codegen: نسخهٔ 1.80.1 و RUST_LOG را بررسی کنید؛ در صورت کمبود فایل‌های generated، build کامل را اجرا کنید.
- تغییر رمز بی‌اثر است: preset فقط fallback است؛ رمز ذخیره‌شدهٔ محلی مقدم است.
