#!/usr/bin/env python3
"""Builds a String Catalog (.xcstrings) from a simple key -> (en, vi) table.

Used once to create the initial catalogs. After that, edit the .xcstrings in
Xcode or by hand; agents add keys with both en and vi values in the same PR.
"""
import json
import sys


def catalog(table):
    strings = {}
    for key in sorted(table):
        en, vi = table[key]
        strings[key] = {
            "extractionState": "manual",
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": en}},
                "vi": {"stringUnit": {"state": "translated", "value": vi}},
            },
        }
    return {"sourceLanguage": "en", "strings": strings, "version": "1.0"}


FEATURES = {
    "tab.overview": ("Overview", "Tổng quan"),
    "tab.history": ("History", "Lịch sử"),
    "tab.reports": ("Reports", "Báo cáo"),
    "tab.settings": ("Settings", "Cài đặt"),
    "common.cancel": ("Cancel", "Hủy"),
    "common.close": ("Close", "Đóng"),
    "common.delete": ("Delete", "Xóa"),
    "common.save": ("Save", "Lưu"),
    "overview.title": ("Overview", "Tổng quan"),
    "overview.spentThisMonth": ("Spent this month", "Đã chi tháng này"),
    "overview.quickHeader": ("Quick add", "Ghi nhanh"),
    "overview.quickPlaceholder": ("e.g. coffee 35k, grab 32k", "VD: cà phê 35k, grab 32k"),
    "overview.recent": ("Recent", "Gần đây"),
    "overview.empty": ("Nothing logged yet.", "Chưa có khoản nào."),
    "overview.saved": ("Saved.", "Đã lưu."),
    "overview.needsReview": (
        "I couldn't read that one. Add the amount with a unit, like 50k.",
        "Chưa đọc được số tiền. Thử ghi kèm đơn vị, ví dụ 50k.",
    ),
    "history.title": ("History", "Lịch sử"),
    "history.empty": ("No transactions yet", "Chưa có giao dịch"),
    "reports.title": ("Reports", "Báo cáo"),
    "reports.comingSoon": ("Charts by category and month are coming.", "Biểu đồ theo danh mục và theo tháng sắp có."),
    "log.open": ("Log", "Ghi"),
    "log.title": ("New transaction", "Khoản mới"),
    "log.mode": ("How", "Cách ghi"),
    "log.mode.text": ("Type", "Gõ"),
    "log.mode.voice": ("Voice", "Giọng nói"),
    "log.mode.photo": ("Photo", "Ảnh"),
    "log.mode.manual": ("Manual", "Thủ công"),
    "log.text.placeholder": ("What did you spend on?", "Bạn đã chi gì?"),
    "log.comingSoon": ("Coming soon.", "Sắp có."),
    "confirm.title": ("Check and save", "Kiểm tra và lưu"),
    "settings.title": ("Settings", "Cài đặt"),
    "settings.primaryCurrency": ("Main currency", "Tiền tệ chính"),
    "settings.pro": ("Upgrade to Pro", "Nâng cấp Pro"),
    "settings.account": ("Account and sign-in are coming.", "Tài khoản và đăng nhập sắp có."),
    "onboarding.title": ("Log spending in a few words", "Ghi chi tiêu chỉ bằng vài chữ"),
    "onboarding.body": (
        "Type, say or snap it. The app reads the amount and the category for you.",
        "Gõ, nói hoặc chụp. Ứng dụng tự đọc số tiền và danh mục.",
    ),
    "onboarding.start": ("Get started", "Bắt đầu"),
    "paywall.title": ("Pro", "Pro"),
    "paywall.placeholder": ("Subscriptions arrive in a later build.", "Gói trả phí sẽ có ở bản sau."),
    "category.food": ("Food & drink", "Ăn uống"),
    "category.coffee": ("Coffee", "Cà phê"),
    "category.groceries": ("Groceries", "Đi chợ"),
    "category.transport": ("Transport", "Di chuyển"),
    "category.shopping": ("Shopping", "Mua sắm"),
    "category.bills": ("Bills", "Hóa đơn"),
    "category.housing": ("Housing", "Nhà ở"),
    "category.health": ("Health", "Sức khỏe"),
    "category.entertainment": ("Entertainment", "Giải trí"),
    "category.education": ("Education", "Học tập"),
    "category.travel": ("Travel", "Du lịch"),
    "category.gifts": ("Gifts", "Quà tặng"),
    "category.family": ("Family", "Gia đình"),
    "category.other": ("Other", "Khác"),
    "category.salary": ("Salary", "Lương"),
    "category.other_income": ("Other income", "Thu nhập khác"),
}

APP = {
    "intent.quickLog.title": ("Log spending", "Ghi chi tiêu"),
    "intent.quickLog.text": ("What you spent", "Khoản đã chi"),
    "intent.quickLog.saved": ("Saved %lld item(s).", "Đã lưu %lld khoản."),
    "intent.quickLog.openApp": (
        "Open the app to finish this one.",
        "Mở ứng dụng để ghi nốt khoản này.",
    ),
}

INFOPLIST = {
    "CFBundleDisplayName": ("ExpenseApp", "ExpenseApp"),
    "NSSpeechRecognitionUsageDescription": (
        "Speech is turned into text on your iPhone so you can log spending by voice.",
        "Giọng nói được chuyển thành chữ ngay trên iPhone để bạn ghi chi tiêu bằng giọng nói.",
    ),
    "NSMicrophoneUsageDescription": (
        "The microphone is used only while you hold the voice log button.",
        "Micro chỉ được dùng khi bạn giữ nút ghi bằng giọng nói.",
    ),
    "NSCameraUsageDescription": (
        "The camera is used to photograph receipts.",
        "Camera dùng để chụp hóa đơn.",
    ),
    "NSPhotoLibraryUsageDescription": (
        "Pick a receipt or a payment screenshot to log it.",
        "Chọn ảnh hóa đơn hoặc ảnh chụp màn hình thanh toán để ghi lại.",
    ),
    "NSFaceIDUsageDescription": (
        "Face ID can lock the app.",
        "Face ID dùng để khóa ứng dụng.",
    ),
}

if __name__ == "__main__":
    targets = {
        "Modules/Sources/Features/Resources/Localizable.xcstrings": FEATURES,
        "App/Resources/Localizable.xcstrings": APP,
        "App/Resources/InfoPlist.xcstrings": INFOPLIST,
    }
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    for path, table in targets.items():
        with open(f"{root}/{path}", "w", encoding="utf-8") as f:
            json.dump(catalog(table), f, ensure_ascii=False, indent=2)
            f.write("\n")
        print(f"wrote {path} ({len(table)} keys)")
