<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📱 Managing the playlists from a phone or a computer

[← All the guides](../README.md) · [🇮🇹 Italiano](../gestire-da-un-altro-dispositivo.md)

Typing addresses with the remote is a pain. With the app for **LG TVs**, for **Android** (phones, tablets, TVs) and for **computers** you can use
the browser of another device connected to the **same home network**. There is nothing to install.

## Connecting

1. In Palinsestra open the management:
   - **LG TV**: at the top of the groups, **Manage**, then **Manage from your phone or computer**;
   - **Android and computers**: **Settings › Other devices**, then **Link a device**.
2. On the phone or the computer open in the browser the address shown, for example `http://192.168.1.50:8755`.
3. Type the six-digit code. **It is needed only the first time**: after that just open the page again (put it among the bookmarks).

✅ **It worked if** the phone shows the page with the playlists of that device.

The page answers only while Palinsestra is open. The changes show right away, even while you are watching a channel.

## From the app, without a browser

If you have Palinsestra on the computer or the phone, open **TVs and other devices…** (from the menu, or **Settings › Other devices**). The app looks
by itself for the TVs and the Android devices with Palinsestra open: choose one and type the code it shows. From there you manage lists, groups and
order as in the page, for several TVs too. If the router changes the TV's address, the app finds it again.

It does not appear? TVs with a version earlier than 0.4.0 do not answer the search, and neither do those on another network. You can also type the
address by hand. On a Mac, at the first search, allow access to the local network.

### Keeping the playlists the same

Under every linked device there is **Keep the playlists the same**. Turn it on and the playlists here and on the TV are joined, without duplicates;
then every change to playlists, groups, order and numbers reaches the other side in a few seconds, in both directions.

- It works while the app and the TV are open. If the TV is off, the changes arrive at the next opportunity.
- The same thing changed on both sides? The one made in the app wins.
- A playlist that is removed does not disappear from the other side by itself: the app asks **Remove there too**, **Put it back** or **Leave as it
  is**.
- Files, derived playlists, Palinsestra servers and favourites stay out.

### From the server, always on

Do you have [Palinsestra Server](using-the-server.md)? Link the devices there: the changes also reach a TV that was off, without keeping the app open.
See [Keeping the TVs the same](using-the-server.md#-keeping-the-tvs-and-the-other-devices-the-same). App and server can be used together on the same
device.

## What you can do

- **Add** an M3U or Xtream Codes list. If you paste an Xtream link (`…/get.php?username=…`) the boxes fill in by themselves. The list is checked
  before it is saved, and the page tells you how many channels it has.
- **Choose what gets in**: as soon as a list is added you tick groups and single channels, then **Import**. Until you do, nothing gets in. You can
  reopen the choice whenever you like with **Choose what to import**.
- **Edit, turn off, move, remove** the lists. Off means it stays there but is not shown.
- **Choose the groups**: tap a list and use the switches. With a huge list this is quicker: **Hide all**, search for “italy”, **Show the found
  ones**.
- **Choose several items together**: **Select several** puts a tick box next to every list or group. Lists are turned on, turned off or removed,
  groups are shown or hidden. On the LG TV: **Select several playlists** and **Select several groups**.
- **Change the order** of lists, groups and channels: drag **⠿**, or tap it for *To the top*, *Up*, *Down*, *To the bottom*. Made a mistake?
  **Undo**.
- **Use a VPN**: with the **VPN** button you add the `.ovpn` or `.conf` file of your service, then you choose what goes through it: a whole list
  (**Goes through**), or a group or a channel (tap **⠿**). See [VPN](using-the-app.md#️-vpn).
- **Give a channel a number, or hide it**: open the group, tap **⠿** and **Number…**, or use the switch.
- **Other settings** of each list: how often it updates, whether to show new groups by itself, the TV guide, the User-Agent, user name and password,
  and the [rules](playlists.md) that hide, rename or move by themselves.
- **Turn on data saving** for the TV or the phone, at the bottom of the page with all the lists, for slow or metered lines. It is not in the server's page:
  there each TV chooses it.
- **Parental control** of the LG TV: PIN, blocked groups and channels ([how it works](lg-tv.md#-parental-control-on-the-tv)). When it is on, changing
  anything takes the PIN.
- **Go back to how it was**: **History**, inside a list, shows every change with date and device. You look at what changed, give the important
  versions a name and restore. **History of the order** is in the page with all the lists. On the app and on the server it also contains the order of
  groups and channels; on the LG TV that is in the history of each list.

The choices stay even when the list updates. The original list is never touched.

## TV numbers (LCN)

In every list, **Order and numbers of the channels** sorts the channels as on the television set: in Italy Rai 1 on 1, Canale 5 on 5. The choice is the
same everywhere (computer, phone, Android TV, LG TV, web page, server), in two steps: first the **Country**, then **National** or a **region**. The
region adds its channels to the national ones.

| Country | National | Regions | Source |
|---|---|---|---|
| Italy | yes | 19 areas, with the local stations | the ministry's lists (MIMIT), national and regional |
| France | yes, with the local stations of the mainland | 11 overseas territories, each with its own numbering | Arcom |
| Hong Kong | yes | do not exist | OFCA, open data |
| United States | does not exist | 54 states and territories: the stations' virtual channels, with their call signs (WABC-TV). By state and not by city: the public data give the town of the licence, not the area served | FCC, public data |

Where regions do not exist, the app says so instead of showing an empty choice. The same goes for the countries that were searched and have no
numbering to use, each with its own reason:

- **it does not exist, or the operator publishes the channels without numbers**: Switzerland (digital terrestrial switched off in 2019), Greece, Poland,
  Romania, Latvia, South Africa; Spain and Germany (no list found);
- **numbers that differ from city to city, without a single official list**: Canada, Brazil, Japan;
- **it exists but the official list was not found or cannot be read**: Portugal, Finland, Russia, Ukraine, Czech Republic, Mexico, Argentina, Malaysia;
- **it exists, but whoever publishes it does not allow it to be republished without consent**: United Kingdom, Ireland, Australia, New Zealand, Hungary;
  for Austria and Sweden it is not written whether it is allowed. Here you can give the channels their numbers yourself.

The other countries have not been searched yet.

Some Italian regions are joined as in the ministry's lists (for example Puglia and Basilicata). In several areas the same number changes from one
province to another: in that case the channels with the same number sit next to each other.

### “All”: a whole playlist in number order

Every playlist has the **All** entry at the top of its groups: its channels in a single list, from 1 up, as on the television set.

- **A channel is there only once**, even if the playlist puts it in several groups: the versions (SD, HD, spare) are underneath.
- **The channels without a number are at the bottom**, in the playlist's order. Hidden groups and channels stay hidden.
- **You have not chosen the country?** The numbers written in the playlist and those given by you apply; if there are none, the playlist's order stays. A
  notice reminds you where to choose country and region.

| Where | With several playlists | With just one |
|---|---|---|
| Computer, phone, Android TV | **All**, under the name of each playlist | **All channels** |
| LG TV, with the server too | **All · name of the playlist**, under “All the channels” | **All the channels** |

A group of the playlist that is already called “All” stays as it is, among the other groups: in the app you recognise the new entry by the icon with the
numbered list. For the list as it is written in the playlist, on the computer and the phone press its name.

### Channels without an LCN number

Not all channels have a number: some broadcast only on the web or by satellite, others have a name in the playlist that is not recognised. They do not
disappear and do not take the number of a channel with a similar name: they stay **at the bottom**, after the numbered ones, with the label **Without an LCN
number**. So “Sportitalia Plus” does not end up on Sportitalia's 60, and the Spanish “Boing” does not take the 40 of the Italian one. If a channel has a number
but was not recognised, open it and choose **Number…**: the number chosen by hand always wins.

Sources, dates and terms of use: [`data/lcn/`](../../../data/lcn/README.md).

## 📋 What is on each device

Without a phone or a computer you do everything from the place where you watch TV:

- **LG TV**: **Manage**, at the top of the groups;
- **Android TV and Fire TV**: **Manage**, at the top of the groups (or from the quick menu);
- **smartphones, tablets and computers**: **Playlist manager › LCN numbers, channels and settings**, at the bottom of the list (on the computer also from the
  **File** menu)

| Setting of a playlist | Computer | Smartphone | Android TV | LG TV | Page in the browser |
|---|---|---|---|---|---|
| Adding M3U and Xtream Codes | ✅ | ✅ | ✅ | ✅ | ✅ |
| Name, on or off, position, removing | ✅ | ✅ | ✅ | ✅ | ✅ |
| Link, user name, password | ✅ | ✅ | ✅ | ✅ | ✅ |
| Adding a file | ✅ | ✅ | ✅ ¹ | ❌ ² | ❌ ² |
| Choosing groups and channels before importing | ✅ | ✅ | ✅ | ✅ | ✅ |
| LCN numbers by country and region | ✅ | ✅ | ✅ | ✅ | ✅ |
| Number chosen by you for a channel | ✅ | ✅ | ✅ | ✅ | ✅ |
| Showing, hiding and sorting the groups | ✅ | ✅ | ✅ | ✅ | ✅ |
| Hiding and sorting the single channels | ✅ | ✅ | ✅ | ✅ | ✅ |
| Automatic rules | ✅ | ✅ | ✅ | ✅ | ✅ |
| Showing new groups by itself | ✅ | ✅ | ✅ | ✅ | ✅ |
| TV guide: adding and removing it | ✅ | ✅ | ✅ | ✅ ³ | ✅ |
| How often it updates, and right now | ✅ | ✅ | ✅ | ✅ | ✅ |
| Adaptive interval | ✅ | ✅ | ✅ | ❌ ⁴ | ✅ ⁴ |
| User-Agent | ✅ | ✅ | ✅ | ✅ | ✅ |
| VPN for playlist, group or channel | ✅ | ✅ ⁵ | ✅ | ✅ | ✅ |
| History and restore | ✅ | ✅ | ✅ | ✅ | ✅ |
| [Exporting to a file](playlists.md#exporting) | ✅ | ✅ | ✅ ⁸ | ❌ ⁸ | ✅ |
| Turning on synchronisation | ✅ | ✅ | ✅ | ❌ ⁶ | ❌ ⁶ |
| Derived playlists, comparison, cleaning up duplicates, editor | ✅ | ✅ | ✅ ¹ | ❌ ⁷ | ❌ ⁷ |

1. From **Manage › Files, guides and other playlist options**. These windows are designed for fingers and mice: with the remote they are less handy, and on
   some TVs the system has nothing to choose a file with.
2. LG [does not let apps read USB sticks](https://forum.webostv.developer.lge.com/t/service-to-see-usb-storage/2820), and the page accepts only addresses:
   put the file at a web address.
3. On the LG TV the guide you add applies to that list, in place of its own. In the app the guides apply to all the playlists.
4. It is not needed on the LG TV: it reads the lists again at every start. The page shows it when it manages the app.
5. On iPhone and iPad there is no VPN.
6. Synchronisation is led by the app or the server: you turn it on there, for each device.
7. They are tools for preparing the lists: the app has them, and the server's administration has the duplicates and the derived playlists
   ([how](using-the-server.md)). The LG TV already joins the duplicates by itself.
8. Apps for LG TVs cannot write files, and many Android TVs have nothing to choose where to save with: open the page from a phone or a computer, and the file is
   downloaded there.

**Proxy** and maximum waiting time do not belong to a playlist but to the whole app (**Settings**); they are not on the LG TV, where you use the VPN. The maximum
number of connections and the icon of a playlist do not exist anywhere. If the TV uses **Palinsestra Server**, the playlists are managed in the server's page.

These do not travel with synchronisation, so they stay on each device: interval, User-Agent, rules, numbers chosen by you and single hidden channels.

## Security

- It answers only devices on the home network, and only with the code. After five mistakes the code is no longer valid.
- Passwords and complete addresses that were saved **cannot be read back** from the page, only replaced. Only a Palinsestra app linked with the code receives
  them, because it needs them to keep the playlists the same.
- Files, keys and passwords of the VPNs can only be added, never read back, and do not take part in the synchronisation of the playlists.
- The connection **is not encrypted**: use it on a network you trust, not on a hotel's.
- To take everybody's access away: **Unlink all**, on the TV or in the Settings. From the phone: **Unlink this device**.

## If something goes wrong

- **The page does not open.** Is Palinsestra open? Are phone and TV on the same network (not the “guest” one)? The address may change if the router gives a new
  one: you find it on the same screen as the code.
- **“Palinsestra is not answering”.** The page tries again by itself: if the TV was off, wait for the app to be open again.
- **A channel does not take its number.** The name in the list is too different: open it and choose **Number…**.
