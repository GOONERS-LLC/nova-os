// Nova Settings: the window (main.cpp) and the Nova OS pages (pages.cpp).
#pragma once

#include <KCModule>
#include <KPluginMetaData>
#include <QCheckBox>
#include <QComboBox>
#include <QHash>
#include <QLabel>
#include <QLineEdit>
#include <QListWidget>
#include <QPointer>
#include <QPushButton>
#include <QStackedWidget>
#include <QVBoxLayout>
#include <functional>

using Done = std::function<void(bool ok, const QString &output)>;
using Options = QList<QPair<QString, QString>>;     // value, text

struct Category {
    QString key, title, icon, about;
    QStringList pages;      // KDE settings pages by plugin name, in the order they are shown
};
const QList<Category> &categories();

// Every command runs in the background, so a slow one never freezes the window or Linda.
void run(const QStringList &command, Done done = {}, std::function<void(const QString &)> line = {});
void launch(const QStringList &command);

// A page of controls, each with the name Linda reads.
class Page : public QWidget
{
public:
    explicit Page(const QString &title);
    void section(const QString &text);
    QLabel *note(const QString &text);      // Tab stops on it, so Linda reads it in its place
    QPushButton *button(const QString &text, std::function<void()> act, const QString &about = {});
    void command(const QString &text, const QStringList &command, const QString &about = {});   // left out when not installed
    QCheckBox *toggle(const QString &text, bool on, std::function<void(bool)> set, const QString &about = {});
    // The state comes from a command: isOn gets whether it worked and what it printed.
    QCheckBox *toggle(const QString &text, const QStringList &ask, std::function<bool(bool, const QString &)> isOn,
                      std::function<void(bool)> set, const QString &about = {});
    QComboBox *choice(const QString &text, const Options &options, const QString &now, std::function<void(const QString &)> set);

private:
    template<typename T> T *put(T *w) { box->insertWidget(box->count() - 1, w); return w; }
    QVBoxLayout *box;
};

class Settings : public QWidget
{
public:
    Settings();
    bool open(const QString &what);     // a category, one of its other names, or a KDE page
    int listPages() const;
    int selfTest();

protected:
    void keyPressEvent(QKeyEvent *event) override;
    void closeEvent(QCloseEvent *event) override;

private:
    QStringList pagesOf(const QString &key) const;
    bool openKcm(const QString &id);
    void closeKcm();
    bool leave();           // false when the owner wants to stay on a page with unsaved changes
    void goBack();
    void setWindow(const QString &page = {});
    void showCategory(const QString &key);
    void enterPage();
    void find(const QString &text);
    void say(const QString &text);      // Linda speaks it

    // pages.cpp
    Page *make(const Category &category);
    void addSystem(Page *p);
    void addUpdate(Page *p);
    void addLook(Page *p);
    void addNova(Page *p);
    void addAccounts(Page *p);
    void addAccessibility(Page *p);
    void addAbout(Page *p);
    void helper(const QStringList &arguments, const QString &done, const QString &failed);
    void askAndSet(const QString &title, const QString &prompt, const QString &now, const QString &action, const QString &done, const QString &failed);

    QHash<QString, KPluginMetaData> kcms;
    QStringList hardware;                   // Info Centre pages, shown under "About this computer"
    QHash<QString, QWidget *> pages;
    QString current, fullName;
    QLineEdit *search;
    QListWidget *list;
    QStackedWidget *stack;
    QWidget *bar, *holder = nullptr;
    QPushButton *back, *standard, *undo, *apply;
    QPointer<QPushButton> opener;
    QPointer<KCModule> module;
};
