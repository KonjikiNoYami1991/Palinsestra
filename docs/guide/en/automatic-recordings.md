<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ⏺️ Automatic recordings

[← All the guides](../README.md) · [🇮🇹 Italiano](../registrazioni-automatiche.md)

A **rule** is an order you give only once: “every time this programme appears in the guide, record it”. From then on Palinsestra looks at the TV guide by itself,
every hour and every time the guide updates, and schedules the recordings of the next 7 days. Whoever comes from enigma2 set-top boxes knows it as AutoTimer: that
is the idea.

You need a [TV guide](words.md#-channels-and-lists) for the channels you care about: without a guide Palinsestra does not know what is on.

- **In the app** (PC and Mac): the rules work as long as the app is open.
- **On the server**: they always work, even with TVs and computers switched off. The server's rules, with every option, are created and changed
  from wherever you like: TV, phone, app and the server's page.

## Creating a rule

- **In the app**: click a programme in the guide and choose **Always record…**, or press **H** to open the **Recordings** and then the **+** at the top.
- **On the server**: open the administration page (`http://server-address:8750/admin`), section **Automatic recordings**, and open **New rule**.
- **On the LG TV linked to the server**: open **Recordings**; at the bottom of the list there is **New automatic rule…**. Every option is a line: OK changes it,
  **Save** is at the top. To change a rule choose the rule and then **Edit…**.
- **On the phone or in a browser**: in the page for watching (`http://server-address:8750`), **Recordings** and then **New automatic rule…**, or **Edit** next to the
  rule.
- **In the app linked to the server**: in **Recordings**, in the server's part, **New automatic rule…** or the pencil next to the rule.

The rules on the server need the permission to record. Whoever does not manage the server has to choose at least one channel: whole groups and “all the channels” are for
whoever manages it.

The things everybody needs are in plain sight:

| Field | What it does |
|---|---|
| **Title** | The words to look for. Capitals and accents do not count: “cafe” finds “Café”. |
| **The title…** | *contains these words*, *starts like this*, *is exactly this*, or *regular expression* (see below). |
| **Search subtitle and plot too** | Useful for an actor, a team, a subject. |
| **Channels or groups** | None = all the channels. You can choose several channels and whole groups of your list: channels that join the group in the future are included. |
| **Days** and **Start time** | Only the programmes that start on those days and in that time slot. A slot such as 22:00–01:00 goes past midnight. |
| **To keep** | Keeps only the latest recordings of the rule and deletes the oldest. Handy for the news. |

Before saving press **What would it record?**: you see the programmes found right away, without recording anything. If the list is empty the rule stays valid for the
guide to come.

✅ **It worked if** the rule appears in the list with the number of programmes it has put on the schedule.

## Advanced options

They are closed so as not to crowd the window: they open with a click on **Advanced options**. None is compulsory.

| Option | What it does |
|---|---|
| **Name of the rule** | A name of yours instead of the title searched for, to recognise it in the list. |
| **Match case** | “NEWS” no longer finds “News”. |
| **Must contain** / **Must not contain** | More filters, one per line. They are looked for in title, subtitle and plot; for one place only start the line with `title:`, `subtitle:` or `plot:`. Example: `plot: repeat` in “Must not contain”. |
| **If an episode is shown again** | Normally it is recorded only once, even if the repeat is on another channel. You can ask for once per channel, or every showing. If nothing could be recorded (channel off, disk full) the next showing is tried. Programmes that the guide describes with the same words every day at the same hour, such as the news, count as new each time. |
| **Period when it applies** | The rule applies only between two dates: for a tournament, a festival, the holidays. |
| **Minimum and maximum length** | Skips 5-minute previews or 6-hour marathons. |
| **Extra minutes before and after** | Margins different from the general ones for this rule only (sport often finishes late). |
| **Subfolder** | The rule's recordings go into a folder of their own inside that of the recordings, for example `Series/Detective`. |
| **File name** | Normally `YYYY.MM.DD-HH.mm.SS.mmm-channel-programme`. You can write your own with `{title}`, `{channel}`, `{date}` and `{time}`, for example `{title} {date}`. |
| **Stop after** | The rule stops by itself after that number of recordings. |
| **If the provider has no free connections** | See “Two programmes at the same time”. |

Folders and names always become valid for Windows too: signs such as `: ? * "` are removed by themselves. The space on the disk is checked as for any other recording.

### Regular expressions

A regular expression is a small formula for describing a text. You need it only if the words are not enough.

| Type | It finds |
|---|---|
| `^news` | titles that start with “news” |
| `^news ?\d$` | “News1”, “News 2”, “NEWS 3”, but not “Newsroom” |
| `film\|cinema` | titles with “film” or with “cinema” |
| `s\d{2}e\d{2}` | titles with an episode's code, such as “S01E12” |
| `\btour\b` | the word “tour” on its own, not “tourist” |

You can use letters, `.`, `[a-z]`, `[^0-9]`, `\d \w \s \b`, `^`, `$`, brackets, `|`, `* + ?` and `{2,5}`.

> **What is not there, and why.** The forms `(?=…)`, `(?!…)` and the references `\1` are not accepted. With those forms a badly written expression can keep a computer
> busy for hours, and a server must always stay awake. Palinsestra uses a method that always finishes in an instant, whatever you type. To leave something out there is
> **Must not contain**. If the expression has an error, the rule is not saved and you read right away what is wrong.

## Two programmes at the same time

Many subscriptions allow only one connection at a time: two recordings together on two different channels would not work. If the list is an **Xtream Codes** access, the
provider declares how many connections it gives and Palinsestra respects it by itself:

- recordings chosen by hand are never touched;
- between two rules, the one with the higher priority goes through (**this rule goes first**); with equal priority, the one already scheduled stays;
- the rule left out does not lose the episode: it takes the **next repeat** at a free time. In the list of the rules you read how many programmes were skipped for this
  reason.

Two programmes on the same channel use a single connection. With other lists the number of connections is not declared anywhere: there the usual notice stays.

## Channels that cannot be recorded

Protected channels (DRM) can only be watched: Palinsestra does not get around the protection, so it does not record them. The same goes for YouTube and Twitch channels,
which open with their official player. If you try to record them you read the reason right away, and a rule skips them saying which channels it does not record, instead of
failing when the programme is on. If the same channel also has an unprotected version, that one is recorded,
[even if it is in another playlist](using-the-server.md#️-recording).

## Taking the rules elsewhere

**Export…** saves all the rules in a file (`palinsestra-rules.json`); **Import** reads them back, in the app or on the server. In the app they are in the button with the
two arrows at the top of the Recordings; on the server they are above **New rule**. The channels are recognised only if the list is the same: a rule goes
on with those it finds, and if none is there it is refused with a message, those for groups or for all the channels work everywhere.

## If something does not add up

- **The rule finds nothing**: check that the channel has a guide, and try *contains these words* with a single word.
- **It records too much**: narrow it with channels, days and hours, or add a line in **Must not contain**.
- **A recording disappeared from the list**: at that hour the guide now has something else on that channel. If the programme only moved, the recording follows it.
- **It skipped an episode**: if it was a repeat, that is on purpose. If a connection was already in use you read it in the list of the rules.
- **The rules from before**: they keep working as always, without touching them.
