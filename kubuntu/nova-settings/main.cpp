// Nova Settings: the one settings app of Nova OS. Categories on the left, as in Windows Settings; on the
// right the Nova OS settings of that category, and a button for each KDE settings page, which opens here.
// Up and Down choose a category, Tab goes into it, Escape or Alt+Left goes back, Ctrl+F searches.
//
//   nova-settings [category or page]   nova-settings update, nova-settings kcm_kscreen
//   nova-settings --list               every KDE page and the category it is in
//   nova-settings --self-test          opens every page once; fails when one does not load
#include "settings.h"

#include <KCModuleLoader>
#include <QAccessible>
#include <QApplication>
#include <QElapsedTimer>
#include <QHBoxLayout>
#include <QKeyEvent>
#include <QMessageBox>
#include <QScrollArea>
#include <QSet>
#include <QTextStream>
#include <QTimer>
#include <algorithm>

using namespace Qt::StringLiterals;

// A page that is not named here is shown under "More settings".
const QList<Category> &categories()
{
    static const QList<Category> all = {
        {u"system"_s, u"System"_s, u"computer"_s, u"Display, sound, notifications, power"_s,
         {u"kcm_kscreen"_s, u"kcm_nightlight"_s, u"kcm_nighttime"_s, u"kcm_pulseaudio"_s, u"kcm_soundtheme"_s, u"kcm_notifications"_s,
          u"kcm_powerdevilprofilesconfig"_s, u"kcm_smserver"_s, u"kcm_kwinxwayland"_s}},
        {u"update"_s, u"Nova OS Update"_s, u"system-software-update"_s, u"Updates, and the last version that worked"_s, {}},
        {u"devices"_s, u"Bluetooth and devices"_s, u"preferences-desktop-peripherals"_s, u"Bluetooth, mouse, touchpad, printers"_s,
         {u"kcm_bluetooth"_s, u"kcm_mouse"_s, u"kcm_touchpad"_s, u"kcm_touchscreen"_s, u"kcm_kwintouchscreen"_s, u"kcm_tablet"_s,
          u"kcm_gamecontroller"_s, u"kcm_printer_manager"_s, u"kcm_bolt"_s, u"kcm_device_automounter"_s, u"kcm_solid_actions"_s}},
        {u"network"_s, u"Network and internet"_s, u"preferences-system-network"_s, u"Wi-Fi, wired, VPN, hotspot, firewall"_s,
         {u"kcm_networkmanagement"_s,
          u"kcm_firewall"_s, u"kcm_proxy"_s}},
        {u"look"_s, u"Appearance"_s, u"preferences-desktop-theme"_s, u"Dock, wallpaper, colours, text, window buttons"_s,
         {u"kcm_wallpaper"_s, u"kcm_lookandfeel"_s, u"kcm_colors"_s, u"kcm_fonts"_s, u"kcm_fontinst"_s, u"kcm_icons"_s, u"kcm_cursortheme"_s,
          u"kcm_style"_s, u"kcm_desktoptheme"_s, u"kcm_kwindecoration"_s, u"kcm_splashscreen"_s, u"kcm_plymouth"_s, u"kcm_sddm"_s,
          u"kcm_animations"_s, u"kcm_qtquicksettings"_s}},
        {u"windows"_s, u"Desktop and windows"_s, u"preferences-system-windows"_s, u"Window behaviour, virtual desktops, search"_s,
         {u"kcm_workspace"_s, u"kcm_kwinoptions"_s, u"kcm_kwinrules"_s, u"kcm_kwintabbox"_s, u"kcm_kwinscreenedges"_s, u"kcm_kwin_virtualdesktops"_s,
          u"kcm_kwin_effects"_s, u"kcm_kwin_scripts"_s, u"kcm_activities"_s, u"kcm_landingpage"_s, u"kcm_plasmasearch"_s, u"kcm_krunnersettings"_s,
          u"kcm_baloofile"_s}},
        {u"apps"_s, u"Apps"_s, u"preferences-desktop-default-applications"_s, u"Default apps, apps that start at sign-in"_s,
         {u"kcm_componentchooser"_s, u"kcm_filetypes"_s, u"kcm_autostart"_s, u"kcm_desktoppaths"_s, u"kcm_app-permissions"_s, u"kcm_kded"_s}},
        {u"nova"_s, u"Nova apps"_s, u"nova-os"_s, u"Goontionary, soundboard, voice"_s, {}},
        {u"accounts"_s, u"Accounts"_s, u"preferences-system-users"_s, u"Your name, password, online accounts"_s,
         {u"kcm_users"_s, u"kcm_kaccounts"_s, u"kcm_kwallet5"_s, u"kcm_kwallet"_s}},
        {u"time"_s, u"Time and language"_s, u"preferences-system-time"_s, u"Date, region, keyboard, shortcuts, spelling"_s,
         {u"kcm_clock"_s, u"kcm_regionandlang"_s, u"kcm_keyboard"_s, u"kcm_virtualkeyboard"_s, u"kcm_keys"_s, u"kcmspellchecking"_s}},
        {u"accessibility"_s, u"Accessibility"_s, u"preferences-desktop-accessibility"_s, u"Linda, speech, contrast, keys"_s, {u"kcm_access"_s}},
        {u"privacy"_s, u"Privacy and security"_s, u"preferences-security"_s, u"Screen lock, camera, microphone, history"_s,
         {u"kcm_screenlocker"_s, u"kcm_recentFiles"_s, u"kcm_feedback"_s}},
        {u"gaming"_s, u"Gaming"_s, u"applications-games"_s, u"Game mode"_s, {}},
        {u"about"_s, u"About this computer"_s, u"help-about"_s, u"Version, hardware, problem report"_s, {u"kcm_about-distro"_s, u"kcm_energyinfo"_s}},
        {u"more"_s, u"More settings"_s, u"configure"_s, u"Everything else"_s, {}},
    };
    return all;
}

Settings::Settings()
{
    resize(1120, 760);
    for (const QString &where : {u"plasma/kcms/systemsettings"_s, u"plasma/kcms/systemsettings_qwidgets"_s, u"plasma/kcms/kinfocenter"_s}) {
        const auto found = KPluginMetaData::findPlugins(where, [](const KPluginMetaData &m) {
            const auto platforms = m.value(u"X-KDE-OnlyShowOnQtPlatforms"_s, QStringList());
            // Pages for phones say so; KDE's own settings app leaves them out on a PC as well.
            const auto forms = m.formFactors();
            const bool pc = forms.isEmpty() || forms.contains(u"desktop"_s) || forms.contains(u"all"_s);
            const bool here = std::any_of(platforms.begin(), platforms.end(), [](const QString &p) { return QGuiApplication::platformName().startsWith(p); });
            return pc && (platforms.isEmpty() || here);
        });
        for (const auto &m : found) {
            if (!kcms.contains(m.pluginId())) {
                kcms.insert(m.pluginId(), m);
                if (where.endsWith(u"kinfocenter"_s)) hardware << m.pluginId();
            }
        }
    }
    hardware.sort();
    for (const QString &path : {u"plasma/kcms/kcm_about-distro"_s, u"plasma/kcms/kcm_energyinfo"_s, u"plasma/kcms/desktop/kcm_krunnersettings"_s}) {
        const KPluginMetaData m(path);
        if (m.isValid()) kcms.insert(m.pluginId(), m);
    }

    auto *side = new QWidget;
    side->setFixedWidth(290);
    auto *s = new QVBoxLayout(side);
    s->setContentsMargins(12, 14, 12, 12);
    search = new QLineEdit;
    search->setPlaceholderText(u"Search settings"_s);
    search->setAccessibleName(u"Search settings"_s);
    search->setClearButtonEnabled(true);
    list = new QListWidget;
    list->setAccessibleName(u"Categories"_s);
    list->setFrameShape(QFrame::NoFrame);
    list->setIconSize({24, 24});
    list->setStyleSheet(u"QListWidget { background: transparent; } QListWidget::item { padding: 8px 6px; border-radius: 8px; }"_s);
    s->addWidget(search);
    s->addWidget(list);
    for (const Category &c : categories()) {
        auto *item = new QListWidgetItem(QIcon::fromTheme(c.icon), c.title, list);
        item->setData(Qt::UserRole, c.key);
        item->setData(Qt::AccessibleDescriptionRole, c.about);
    }

    stack = new QStackedWidget;
    bar = new QWidget;
    auto *b = new QHBoxLayout(bar);
    b->setContentsMargins(16, 8, 16, 12);
    back = new QPushButton(QIcon::fromTheme(u"go-previous"_s), u"Back"_s);
    standard = new QPushButton(u"Defaults"_s);
    undo = new QPushButton(u"Reset"_s);
    apply = new QPushButton(u"Apply"_s);
    b->addWidget(back);
    b->addStretch();
    b->addWidget(standard);
    b->addWidget(undo);
    b->addWidget(apply);
    bar->hide();
    auto *right = new QVBoxLayout;
    right->setContentsMargins(0, 0, 0, 0);
    right->addWidget(stack, 1);
    right->addWidget(bar);
    auto *all = new QHBoxLayout(this);
    all->setContentsMargins(0, 0, 0, 0);
    all->setSpacing(0);
    all->addWidget(side);
    all->addLayout(right, 1);

    connect(list, &QListWidget::currentItemChanged, this, [this](QListWidgetItem *item) { if (item) showCategory(item->data(Qt::UserRole).toString()); });
    connect(list, &QListWidget::itemActivated, this, [this] { enterPage(); });
    connect(search, &QLineEdit::textChanged, this, &Settings::find);
    connect(search, &QLineEdit::returnPressed, this, [this] { enterPage(); });
    connect(back, &QPushButton::clicked, this, [this] { goBack(); });
    connect(apply, &QPushButton::clicked, this, [this] { if (module) { module->save(); say(u"Saved"_s); } });
    connect(undo, &QPushButton::clicked, this, [this] { if (module) module->load(); });
    connect(standard, &QPushButton::clicked, this, [this] { if (module) module->defaults(); });
    list->setCurrentRow(0);
    list->setFocus();
}

bool Settings::open(const QString &what)
{
    static const QHash<QString, QString> other = {
        {u"linda"_s, u"accessibility"_s}, {u"reader"_s, u"accessibility"_s}, {u"sound"_s, u"system"_s}, {u"power"_s, u"system"_s},
        {u"display"_s, u"system"_s}, {u"personalisation"_s, u"look"_s}, {u"dock"_s, u"look"_s}, {u"updates"_s, u"update"_s},
        {u"wifi"_s, u"network"_s}, {u"bluetooth"_s, u"devices"_s}};
    const QString key = other.value(what, what);
    for (int i = 0; i < list->count(); ++i) {
        if (list->item(i)->data(Qt::UserRole) == key) {
            if (list->currentRow() == i) showCategory(key);
            else list->setCurrentRow(i);
            QTimer::singleShot(0, this, [this] { enterPage(); });
            return true;
        }
    }
    return kcms.contains(key) && openKcm(key);
}

QStringList Settings::pagesOf(const QString &key) const
{
    QStringList named, result;
    for (const Category &c : categories()) {
        named += c.pages;
        if (c.key == key) result = c.pages;
    }
    if (key == u"more"_s) {
        for (auto it = kcms.begin(); it != kcms.end(); ++it) {
            if (!named.contains(it.key()) && !hardware.contains(it.key())) result << it.key();
        }
        result.sort();
    }
    if (key == u"about"_s) result += hardware;
    result.removeIf([this](const QString &id) { return !kcms.contains(id); });
    return result;
}

int Settings::listPages() const
{
    QTextStream out(stdout);
    for (const Category &c : categories()) {
        const auto ids = pagesOf(c.key);
        for (const QString &id : ids) out << c.key << " | " << id << " | " << kcms[id].name() << "\n";
    }
    return 0;
}

int Settings::selfTest()
{
    const auto settle = [](int ms) {
        QElapsedTimer t;
        t.start();
        while (t.elapsed() < ms) QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
    };
    QTextStream out(stdout);
    QSet<QString> seen;
    int bad = 0;
    for (const Category &c : categories()) {
        open(c.key);
        settle(150);
        out << "category " << c.key << ": " << stack->currentWidget()->findChildren<QAbstractButton *>().size() << " buttons\n";
        const auto ids = pagesOf(c.key);
        for (const QString &id : ids) {
            seen << id;
            out << "opening " << id << Qt::endl;        // after a crash this is the page it was
            const bool ok = openKcm(id);
            settle(250);
            out << (ok ? "ok: page " : "BAD: page ") << id << " | " << kcms[id].name() << Qt::endl;
            bad += !ok;
            closeKcm();
        }
    }
    for (auto it = kcms.begin(); it != kcms.end(); ++it) {
        if (!seen.contains(it.key())) {
            out << "BAD: not shown anywhere: " << it.key() << "\n";
            ++bad;
        }
    }
    out << seen.size() << " pages, " << bad << " bad\n";
    return bad || seen.isEmpty() ? 1 : 0;
}

void Settings::keyPressEvent(QKeyEvent *event)
{
    if (event->key() == Qt::Key_Escape || (event->key() == Qt::Key_Left && event->modifiers() & Qt::AltModifier)) goBack();
    else if (event->key() == Qt::Key_F && event->modifiers() & Qt::ControlModifier) search->setFocus();
    else QWidget::keyPressEvent(event);
}

void Settings::closeEvent(QCloseEvent *event)
{
    if (!leave()) event->ignore();
}

void Settings::say(const QString &text)
{
    QAccessibleAnnouncementEvent event(this, text);
    QAccessible::updateAccessibility(&event);
}

bool Settings::leave()
{
    if (!module || !module->needsSave()) return true;
    const auto answer = QMessageBox::question(this, u"Save your changes?"_s, u"You changed something on this page."_s,
                                              QMessageBox::Save | QMessageBox::Discard | QMessageBox::Cancel, QMessageBox::Save);
    if (answer == QMessageBox::Save) module->save();
    return answer != QMessageBox::Cancel;
}

void Settings::closeKcm()
{
    if (!holder) return;
    QWidget *old = holder;
    holder = nullptr;
    module = nullptr;
    if (pages.contains(current)) stack->setCurrentWidget(pages[current]);
    stack->removeWidget(old);
    old->deleteLater();
    bar->hide();
}

void Settings::goBack()
{
    if (!holder) {
        list->setFocus();
        return;
    }
    if (!leave()) return;
    closeKcm();
    setWindow();
    if (opener) opener->setFocus();
    else enterPage();
}

void Settings::setWindow(const QString &page)
{
    const QString category = list->currentItem() ? list->currentItem()->text() : QString();
    setWindowTitle((page.isEmpty() ? category : page) + u" - Settings"_s);
}

void Settings::showCategory(const QString &key)
{
    if (!leave()) {
        const QSignalBlocker quiet(list);
        for (int i = 0; i < list->count(); ++i) {
            if (list->item(i)->data(Qt::UserRole) == current) list->setCurrentRow(i);
        }
        return;
    }
    closeKcm();
    current = key;
    if (!pages.contains(key)) {
        for (const Category &c : categories()) {
            if (c.key != key) continue;
            auto *area = new QScrollArea;
            area->setWidgetResizable(true);
            area->setFrameShape(QFrame::NoFrame);
            area->setFocusPolicy(Qt::NoFocus);
            area->setWidget(make(c));
            stack->addWidget(area);
            pages.insert(key, area);
        }
    }
    stack->setCurrentWidget(pages[key]);
    setWindow();
}

void Settings::enterPage()
{
    QWidget *page = pages.value(current);
    if (!page) return;
    const auto all = page->findChildren<QWidget *>();
    for (QWidget *w : all) {
        if (w->isVisibleTo(page) && w->isEnabled() && w->focusPolicy() & Qt::TabFocus) {
            w->setFocus(Qt::TabFocusReason);
            return;
        }
    }
}

bool Settings::openKcm(const QString &id)
{
    if (!leave()) return false;
    closeKcm();
    opener = qobject_cast<QPushButton *>(focusWidget());
    holder = new QWidget;
    auto *box = new QVBoxLayout(holder);
    box->setContentsMargins(8, 8, 8, 0);
    KCModule *m = KCModuleLoader::loadModule(kcms[id], holder);
    // A broken module gives a page that only explains the error.
    const bool ok = qstrcmp(m->metaObject()->className(), "KCMError") != 0;
    box->addWidget(m->widget(), 1);
    module = m;
    stack->addWidget(holder);
    stack->setCurrentWidget(holder);
    const auto buttons = m->buttons();
    standard->setVisible(buttons & KCModule::Default);
    apply->setVisible(buttons & KCModule::Apply);
    undo->setVisible(buttons & KCModule::Apply);
    apply->setEnabled(false);
    undo->setEnabled(false);
    connect(m, &KCModule::needsSaveChanged, this, [this, m] {
        if (module != m) return;
        apply->setEnabled(m->needsSave());
        undo->setEnabled(m->needsSave());
    });
    connect(m, &KCModule::representsDefaultsChanged, this, [this, m] { if (module == m) standard->setEnabled(!m->representsDefaults()); });
    m->load();
    bar->show();
    setWindow(kcms[id].name());
    m->widget()->setFocus(Qt::TabFocusReason);
    return ok;
}

void Settings::find(const QString &text)
{
    if (text.trimmed().isEmpty()) {
        showCategory(list->currentItem()->data(Qt::UserRole).toString());
        return;
    }
    if (!leave()) return;
    closeKcm();
    const auto words = text.trimmed().split(u' ', Qt::SkipEmptyParts);
    const auto fits = [&](const QString &where) {
        return std::all_of(words.begin(), words.end(), [&](const QString &w) { return where.contains(w, Qt::CaseInsensitive); });
    };
    auto *p = new Page(u"Search results"_s);
    int n = 0;
    for (const Category &c : categories()) {
        if (fits(c.title + u' ' + c.about)) {
            ++n;
            p->button(c.title, [this, key = c.key] { open(key); }, c.about);
        }
        const auto ids = pagesOf(c.key);
        for (const QString &id : ids) {
            const KPluginMetaData &m = kcms[id];
            if (!fits(m.name() + u' ' + m.description() + u' ' + m.value(u"X-KDE-Keywords"_s, QString()))) continue;
            ++n;
            p->button(m.name(), [this, id] { openKcm(id); }, m.description());
        }
    }
    if (!n) p->note(u"Nothing found."_s);
    current = u"search"_s;
    auto *area = qobject_cast<QScrollArea *>(pages.value(current));
    if (!area) {
        area = new QScrollArea;
        area->setWidgetResizable(true);
        area->setFrameShape(QFrame::NoFrame);
        area->setFocusPolicy(Qt::NoFocus);
        stack->addWidget(area);
        pages.insert(current, area);
    }
    area->setWidget(p);
    stack->setCurrentWidget(area);
    say(n == 1 ? u"1 result"_s : u"%1 results"_s.arg(n));
}

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    QApplication::setApplicationName(u"nova-settings"_s);
    QApplication::setDesktopFileName(u"nova-settings"_s);
    QApplication::setWindowIcon(QIcon::fromTheme(u"preferences-system"_s));
    Settings window;
    const QString what = QApplication::arguments().value(1);
    if (what == u"--list"_s) return window.listPages();
    window.show();
    if (what == u"--self-test"_s) return window.selfTest();
    if (!what.isEmpty() && !window.open(what)) QTextStream(stderr) << "There is no settings page called " << what << "\n";
    return QApplication::exec();
}
