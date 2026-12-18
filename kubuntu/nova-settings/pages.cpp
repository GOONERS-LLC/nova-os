// The Nova OS settings, and the controls they are made of.
#include "settings.h"

#include <QApplication>
#include <QDir>
#include <QFile>
#include <QFileDialog>
#include <QHBoxLayout>
#include <QInputDialog>
#include <QMessageBox>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QSysInfo>
#include <memory>

using namespace Qt::StringLiterals;

static const QString helperPath = u"/usr/local/bin/novaos-settings-helper"_s;

static QString contents(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()).trimmed() : QString();
}

static QString version()
{
    const QString v = contents(u"/etc/nova-os/version"_s);
    return v.isEmpty() ? u"test version"_s : v;
}

static QString onOff(bool on) { return on ? u"on"_s : u"off"_s; }

void run(const QStringList &command, Done done, std::function<void(const QString &)> line)
{
    auto *p = new QProcess(qApp);
    p->setProcessChannelMode(QProcess::MergedChannels);
    auto all = std::make_shared<QString>();
    QObject::connect(p, &QProcess::readyRead, p, [=] {
        const QString text = QString::fromUtf8(p->readAll());
        *all += text;
        if (!line) return;
        const auto lines = text.split(u'\n', Qt::SkipEmptyParts);
        for (const QString &l : lines) line(l.trimmed());
    });
    QObject::connect(p, &QProcess::finished, p, [=](int code, QProcess::ExitStatus status) {
        if (done) done(status == QProcess::NormalExit && code == 0, all->trimmed());
        p->deleteLater();
    });
    QObject::connect(p, &QProcess::errorOccurred, p, [=](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) return;       // the others end in finished()
        if (done) done(false, {});
        p->deleteLater();
    });
    p->start(command.first(), command.mid(1));
}

void launch(const QStringList &command)
{
    QProcess::startDetached(command.first(), command.mid(1));
}

Page::Page(const QString &title)
    : box(new QVBoxLayout(this))
{
    box->setContentsMargins(28, 22, 28, 22);
    box->setSpacing(10);
    auto *heading = new QLabel(title);
    QFont f = heading->font();
    f.setPointSizeF(f.pointSizeF() * 1.7);
    f.setBold(true);
    heading->setFont(f);
    box->addWidget(heading);
    box->addStretch();
}

void Page::section(const QString &text)
{
    auto *l = put(new QLabel(text));
    QFont f = l->font();
    f.setPointSizeF(f.pointSizeF() * 1.1);
    f.setBold(true);
    l->setFont(f);
    l->setContentsMargins(0, 12, 0, 0);
}

QLabel *Page::note(const QString &text)
{
    auto *l = put(new QLabel(text));
    l->setWordWrap(true);
    l->setTextInteractionFlags(Qt::TextSelectableByKeyboard | Qt::TextSelectableByMouse);
    l->setFocusPolicy(Qt::TabFocus);
    return l;
}

QPushButton *Page::button(const QString &text, std::function<void()> act, const QString &about)
{
    auto *b = put(new QPushButton(text));
    b->setStyleSheet(u"text-align: left; padding: 9px 14px;"_s);
    b->setAccessibleDescription(about);
    b->setToolTip(about);
    b->setAutoDefault(true);        // Enter presses it, as Space does
    if (act) connect(b, &QPushButton::clicked, b, [act] { act(); });
    return b;
}

void Page::command(const QString &text, const QStringList &command, const QString &about)
{
    if (!QStandardPaths::findExecutable(command.first()).isEmpty()) button(text, [command] { launch(command); }, about);
}

QCheckBox *Page::toggle(const QString &text, bool on, std::function<void(bool)> set, const QString &about)
{
    auto *c = put(new QCheckBox(text));
    c->setChecked(on);
    c->setAccessibleDescription(about);
    c->setToolTip(about);
    connect(c, &QCheckBox::toggled, c, [set](bool now) { set(now); });
    return c;
}

QCheckBox *Page::toggle(const QString &text, const QStringList &ask, std::function<bool(bool, const QString &)> isOn,
                        std::function<void(bool)> set, const QString &about)
{
    QPointer<QCheckBox> c = toggle(text, false, set, about);
    run(ask, [=](bool ok, const QString &output) {
        if (!c) return;
        const QSignalBlocker quiet(c);
        c->setChecked(isOn(ok, output));
    });
    return c;
}

QComboBox *Page::choice(const QString &text, const Options &options, const QString &now, std::function<void(const QString &)> set)
{
    auto *row = put(new QWidget);
    auto *h = new QHBoxLayout(row);
    h->setContentsMargins(0, 0, 0, 0);
    auto *l = new QLabel(text);
    auto *c = new QComboBox;
    l->setBuddy(c);
    c->setAccessibleName(text);
    for (const auto &[value, name] : options) c->addItem(name, value);
    c->setCurrentIndex(qMax(0, c->findData(now)));
    h->addWidget(l);
    h->addWidget(c, 1);
    connect(c, &QComboBox::activated, c, [=](int i) { set(c->itemData(i).toString()); });
    return c;
}

Page *Settings::make(const Category &c)
{
    auto *p = new Page(c.title);
    if (c.key == u"system"_s) addSystem(p);
    else if (c.key == u"update"_s) addUpdate(p);
    else if (c.key == u"look"_s) addLook(p);
    else if (c.key == u"nova"_s) addNova(p);
    else if (c.key == u"accounts"_s) addAccounts(p);
    else if (c.key == u"accessibility"_s) addAccessibility(p);
    else if (c.key == u"about"_s) addAbout(p);
    else if (c.key == u"privacy"_s) {
        p->section(u"Camera and microphone"_s);
        p->command(u"Camera on or off"_s, {u"camera-toggle"_s});
        p->command(u"Microphone on or off"_s, {u"mic-mute"_s});
    } else if (c.key == u"gaming"_s) {
        p->command(u"Game mode on or off"_s, {u"game-mode"_s});
        p->command(u"Steam"_s, {u"steam"_s});
    }
    const auto ids = pagesOf(c.key);
    if (!ids.isEmpty() && c.key != u"more"_s) p->section(c.key == u"about"_s ? u"Hardware"_s : u"Settings pages"_s);
    for (const QString &id : ids) {
        p->button(kcms[id].name(), [this, id] { openKcm(id); }, kcms[id].description())->setIcon(QIcon::fromTheme(kcms[id].iconName()));
    }
    return p;
}

void Settings::helper(const QStringList &arguments, const QString &done, const QString &failed)
{
    run(QStringList{u"pkexec"_s, helperPath} + arguments, [=, this](bool ok, const QString &) { say(ok ? done : failed); });
}

void Settings::askAndSet(const QString &title, const QString &prompt, const QString &now, const QString &action, const QString &done, const QString &failed)
{
    bool ok = false;
    const QString value = QInputDialog::getText(this, title, prompt, QLineEdit::Normal, now, &ok).trimmed();
    if (ok && !value.isEmpty() && value != now) helper({action, value}, done, failed);
}

void Settings::addSystem(Page *p)
{
    p->section(u"Nova OS sound"_s);
    const QString now = contents(u"/etc/novaos/startup-sound"_s);
    p->choice(u"Start-up sound"_s, {{u"clip"_s, u"Soundboard clip"_s}, {u"soft"_s, u"Soft"_s}, {u"dawn"_s, u"Dawn"_s}, {u"droplet"_s, u"Droplet"_s},
                                    {u"glow"_s, u"Glow"_s}, {u"breeze"_s, u"Breeze"_s}, {u"custom"_s, u"Your own sound"_s}, {u"off"_s, u"Off"_s}},
              now.isEmpty() ? u"clip"_s : now, [this](const QString &value) {
                  run({u"pkexec"_s, helperPath, u"startup-sound"_s, value}, [=, this](bool ok, const QString &) {
                      if (!ok) say(u"The start-up sound could not be changed"_s);
                      else if (value != u"off"_s) launch({u"novaos-startup-sound"_s, u"--preview"_s});
                  });
              });
    p->button(u"Use your own sound file..."_s, [this] {
        const QString file = QFileDialog::getOpenFileName(this, u"Choose a start-up sound"_s, QDir::homePath(),
                                                          u"Sounds (*.wav *.ogg *.oga *.mp3 *.flac *.opus *.m4a)"_s);
        if (!file.isEmpty()) helper({u"startup-sound-custom"_s, file}, u"The start-up sound is changed"_s,
                                    u"That sound could not be used. Choose a sound file up to 10 megabytes."_s);
    }, u"Any sound file up to 10 MB"_s);
    p->command(u"Audio Centre"_s, {u"nova-audio"_s}, u"Microphone, each app's volume, Louder"_s);
}

void Settings::addUpdate(Page *p)
{
    p->note(u"This is Nova OS %1. Updates install once a day while the charger is plugged in, and start at the next restart."_s.arg(version()));
    const QString ready = contents(u"/run/nova-os/ready"_s);
    QPointer<QLabel> state = p->note(ready.isEmpty() ? u"Not checked yet."_s : u"Nova OS %1 is installed. Restart to use it."_s.arg(ready));
    const auto start = [this, state](const QStringList &command, QPushButton *b) {
        QPointer<QPushButton> pressed(b);
        const auto line = [this, state](const QString &text) { if (state) state->setText(text); say(text); };
        b->setEnabled(false);
        if (state) state->setFocus();
        run(command, [=](bool ok, const QString &output) {
            if (pressed) pressed->setEnabled(true);
            if (!ok && output.isEmpty()) line(u"Stopped. Nothing has changed."_s);
        }, line);
    };
    auto *check = p->button(u"Check for updates"_s, {}, u"Asks for your password"_s);
    auto *now = p->button(u"Update now"_s, {}, u"Asks for your password. You can keep working while it installs."_s);
    connect(check, &QPushButton::clicked, this, [=] { start({u"nova-update"_s, u"--check"_s}, check); });
    connect(now, &QPushButton::clicked, this, [=] { start({u"nova-update"_s}, now); });
    p->section(u"Last version that worked"_s);
    p->note(u"The version before an update stays on the disk. When a new version was started twice and did not get to the desktop, the computer "
            "starts the old one by itself. You can also choose it: restart, press Down once in the start menu, then Enter. "
            "Your files are never changed by this."_s);
}

// Reads or changes the dock through Plasma, which keeps its settings.
static void dock(const QString &code, Done done = {})
{
    run({u"gdbus"_s, u"call"_s, u"--session"_s, u"--dest"_s, u"org.kde.plasmashell"_s, u"--object-path"_s, u"/PlasmaShell"_s, u"--method"_s,
         u"org.kde.PlasmaShell.evaluateScript"_s,
         u"panels().forEach(function (p) { p.widgets('org.novaos.dock').forEach(function (w) { w.currentConfigGroup = ['General']; %1 }); });"_s.arg(code)},
        done);
}

void Settings::addLook(Page *p)
{
    p->section(u"Dock"_s);
    QPointer<QComboBox> size = p->choice(u"Icon size"_s, {{u"36"_s, u"Small"_s}, {u"48"_s, u"Medium"_s}, {u"60"_s, u"Large"_s}}, u"48"_s,
        [](const QString &value) {      // the panel is as high as a grown icon and the plate's edges
            dock(u"w.writeConfig('iconSize', %1); w.reloadConfig(); p.height = %2;"_s.arg(value).arg(value.toInt() * 135 / 100 + 23));
        });
    QPointer<QCheckBox> grow = p->toggle(u"Icons grow when you point at them"_s, true, [](bool on) {
        dock(u"w.writeConfig('magnify', %1); w.reloadConfig();"_s.arg(on ? u"true"_s : u"false"_s));
    });
    dock(u"print('size=' + w.readConfig('iconSize', 48) + ' magnify=' + w.readConfig('magnify', true));"_s, [=](bool ok, const QString &output) {
        if (!ok || !size || !grow) return;
        for (int i = 0; i < size->count(); ++i) {
            if (output.contains(u"size="_s + size->itemData(i).toString())) size->setCurrentIndex(i);
        }
        const QSignalBlocker quiet(grow);
        grow->setChecked(!output.contains(u"magnify=false"_s));
    });
    p->button(u"Put the dock and the menu bar back"_s, [this] {
        if (QMessageBox::question(this, u"Put the dock and the menu bar back?"_s,
                                  u"They become as they were when Nova OS was new. Apps you added to the dock leave it."_s) != QMessageBox::Yes) return;
        run({u"nova-desktop"_s, u"reset"_s}, [this](bool ok, const QString &) {
            say(ok ? u"The dock and the menu bar are back"_s : u"The dock and the menu bar could not be put back"_s);
        });
    });
}

void Settings::addNova(Page *p)
{
    const QString g = u"novaos-goontionary"_s, sb = u"novaos-soundboard"_s;
    const auto notOff = [](bool, const QString &o) { return o != u"off"_s; };
    p->section(u"Goontionary"_s);
    p->toggle(u"Goontionary"_s, {g, u"status"_s}, notOff, [=](bool on) { launch({g, onOff(on)}); }, u"Tap Alt three times, or the Copilot key"_s);
    p->toggle(u"Show one at the first sign-in of the day"_s, {g, u"daily"_s}, notOff, [=](bool on) { launch({g, u"daily"_s, onOff(on)}); });
    p->command(u"Show one now"_s, {g, u"--menu"_s});

    p->section(u"Voice and microphone"_s);
    QPointer<QComboBox> voice = p->choice(u"Voice effect"_s, {{u"normal"_s, u"Normal"_s}}, u"normal"_s, [=](const QString &v) { launch({sb, u"voice"_s, v}); });
    run({sb, u"voices"_s}, [=](bool ok, const QString &output) {
        if (!ok || !voice) return;
        static const QRegularExpression space(u"\\s+"_s);
        const auto names = output.split(space, Qt::SkipEmptyParts);
        for (const QString &name : names) {
            if (voice->findData(name) >= 0) continue;
            QString text = name;
            text.replace(u'-', u' ');
            text[0] = text[0].toUpper();
            voice->addItem(text, name);
        }
        run({sb, u"voice"_s}, [=](bool, const QString &now) { if (voice) voice->setCurrentIndex(qMax(0, voice->findData(now))); });
    });
    QPointer<QComboBox> noise = p->choice(u"Noise cancelling"_s, {{u"off"_s, u"Off"_s}, {u"light"_s, u"Light"_s}, {u"medium"_s, u"Medium"_s},
                                                                 {u"strong"_s, u"Strong, only your voice"_s}}, u"off"_s,
                                          [=](const QString &v) { launch({sb, u"noise"_s, v}); });
    run({sb, u"noise"_s}, [=](bool, const QString &now) { if (noise) noise->setCurrentIndex(qMax(0, noise->findData(now))); });
    p->toggle(u"Hear yourself, with the voice effect"_s, {sb, u"hear"_s}, [](bool, const QString &o) { return o == u"on"_s; },
              [=](bool on) { launch({sb, u"hear"_s, onOff(on)}); }, u"Use headphones: through the speakers it echoes"_s);
    p->toggle(u"Soundboard clips go into the microphone"_s, {sb, u"mix"_s}, notOff, [=](bool on) { launch({sb, u"mix"_s, onOff(on)}); },
              u"People in calls and games hear the clips"_s);

    p->section(u"Apps"_s);
    p->command(u"Soundboard"_s, {u"nova-soundboard"_s});
    p->command(u"Audio Centre"_s, {u"nova-audio"_s});
    p->command(u"Calculator"_s, {u"novaculator"_s});
    p->command(u"Player"_s, {u"novaplayer"_s});
}

void Settings::addAccounts(Page *p)
{
    QPointer<QLabel> who = p->note(u"Signed in."_s);
    run({u"getent"_s, u"passwd"_s, qEnvironmentVariable("USER")}, [=, this](bool ok, const QString &output) {
        const auto f = output.split(u':');
        if (!ok || !who || f.size() < 5) return;
        fullName = f[4].section(u',', 0, 0);
        who->setText(u"Signed in as %1, user name %2, on the computer %3."_s.arg(fullName.isEmpty() ? f[0] : fullName, f[0], QSysInfo::machineHostName()));
    });
    p->button(u"Change your name"_s, [this] {
        askAndSet(u"Your name"_s, u"Your name, as Nova OS shows it"_s, fullName, u"full-name"_s, u"Your name is changed"_s,
                  u"Your name could not be changed. Leave out colons and commas."_s);
    });
    p->button(u"Rename this computer"_s, [this] {
        askAndSet(u"Computer name"_s, u"Letters, numbers and dashes"_s, QSysInfo::machineHostName(), u"computer-name"_s, u"This computer is renamed"_s,
                  u"That computer name cannot be used. Use letters, numbers and dashes."_s);
    }, u"The name other devices see on the network"_s);
}

void Settings::addAccessibility(Page *p)
{
    p->section(u"Linda"_s);
    p->toggle(u"Linda screen reader"_s, {u"pgrep"_s, u"-f"_s, u"share/linda/(source/)?linda\\.py"_s}, [](bool ok, const QString &) { return ok; },
              [](bool) { launch({u"screen-reader-toggle"_s}); });
    p->toggle(u"Activity log"_s, QFile::exists(QDir::homePath() + u"/.config/nova-os/activity-log.on"_s),
              [](bool on) { launch({u"novaos-activity-log"_s, onOff(on)}); }, u"Records what Linda says, the keys it hears and system errors"_s);
    p->command(u"Change the voice"_s, {u"voice-switcher"_s});
}

void Settings::addAbout(Page *p)
{
    p->note(u"Nova OS %1, on %2."_s.arg(version(), QSysInfo::prettyProductName()));
    p->command(u"About this computer"_s, {u"about-your-device"_s});
    p->command(u"Make a problem report"_s, {u"novaos-diagnose"_s}, u"Writes a report to the desktop"_s);
}
