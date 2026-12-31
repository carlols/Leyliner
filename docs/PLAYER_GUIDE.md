# Leyliner 1.0 player guide

**WoW Forever · English client**

[First installation](#first-installation) · [Returning players](#returning-players) ·
[First trip](#take-your-first-trip) · [Automatic grouping](#automatic-grouping) ·
[Saved data](#choose-what-to-keep) · [Troubleshooting](#troubleshooting)

Your **Main** uses a Scroll of Liminal Passage to travel to your **Navigator**.
The Navigator is a character on your other account who stays where you want
to arrive. Both characters need to be online together. A Main can register
several Navigators. Each Navigator links to one Main at a time.

## First installation

**Already have Leyliner data?** Go to
[Returning players](#returning-players) before changing any files.

Open the [latest release](https://github.com/flowgon/Leyliner/releases/latest).
Under **Assets**, download the Leyliner file ending in `-forever.zip`.
GitHub’s source archives contain the files used to build the addon.

1. With both clients closed, extract the release ZIP into the
   `Interface/AddOns` folder of each game installation you use. If both
   accounts share an installation, extract it once.
2. Check for `Interface/AddOns/Leyliner/Leyliner.toc`. If there is a second
   Leyliner folder in the path, move the inner addon folder up one level.
3. At character selection, check that **Leyliner** is enabled for both
   characters. If Leyliner reports an addon conflict, disable the listed
   addons before continuing.
4. Log in and wait for each character to enter the world. The travel
   action uses the English item name. Other client languages are unverified.

### Set up each new account once

1. Type `/ley` on the first account. If the window opens, setup is already
   complete on that account. Continue with the other account.
2. If chat says **No Leyliner registration found**, check that this account
   really is new to Leyliner. If you expected existing links,
   [stop here](#missing-or-blocked-saves).
3. Only on a new account, type `/ley init`. Read the prompt, then type
   `/ley confirm` **within 30 seconds** on that same client. If the prompt
   expires, start this step again.
4. Type `/ley` to open the window. Repeat setup on the second account if
   needed. Additional characters on an initialized account skip setup.

If another addon uses `/ley`, try `/leyliner` or `/leycontrol` instead.
Use the same prefix for commands, such as `/leycontrol status`.

## Register a Navigator

1. Invite the other character manually. Form a party of exactly two,
   outside a raid. Decide which character will travel.
2. On the **Main**, open `/ley`, choose **Register Navigator**, check both
   names and select **Send request**.
3. On the **Navigator**, check the Main's name and choose **Accept** before
   the timer expires. Decline if either name is wrong.
4. Check the link on both characters. The Main should see the Navigator
   under **Navigators**. You can reuse the link on later trips.

Repeat registration for each additional Navigator. Once setup is complete,
**Guide** in the sidebar has searchable instructions for your current role.

On your Main, open **Navigators** and click the current sort order to
choose **Name** (the default), **Favourites first** or **Recent reports**.
The choice is saved for the account across reloads and logins. The
**Favourites** filter hides other Navigators for the current session only.

## Take your first trip

1. Leave the Navigator at the destination in a resting area. Keep both
   characters alive, resting, out of combat and in the same two-person party.
   Put a **Scroll of Liminal Passage** in the Main's bags.
2. On the Main's travel panel, check the destination, scroll count and
   mode. Click the mode row to switch modes. Wait for the change to finish
   and for the scroll cooldown to end.
3. On the Main, click **Liminal Passage**. The action targets your party
   member and uses the scroll. If you prefer a key, look for **Liminal
   Passage to registered Navigator** under **Leyliner** in Key Bindings.
4. Accept the game's summon on the Main to travel. Keep the Navigator
   online and in place until the Main arrives.

| Mode | What happens after arrival |
| --- | --- |
| **One-shot** (default) | Once Leyliner confirms arrival, the Navigator leaves the party. Click the logout button on the Navigator if you want to log out. |
| **Stay grouped** | The characters remain together. There is no logout offer. |

If arrival is uncertain, the party may stay together. Check the Main's
location before using another scroll. On the Navigator, **Settings →
Default travel mode** sets the starting mode for the next login or reload.

## Automatic grouping

This account setting starts **off**. For a direct invitation, click
**Invite Main** on the solo Navigator's panel and accept on the Main.
You can do this outside a resting area.

1. After registration, enable **Settings → Automatic grouping** on both
   accounts. Leave the party when you are ready to try it on a later login.
2. Log in the Main first. Keep both characters solo, alive and out of combat.
   By default, both must also be resting.
3. Log in the registered Navigator. Leyliner uses Battle.net to identify
   the online pair. The Navigator requests an invitation, the Main sends it
   and the Navigator accepts the matching invitation.

With **Automatic grouping** on, choose **Grouping requirements** just
below it in Settings. Set it on each account before the Navigator logs in.
The stricter choice applies.

| Requirement | Who must be resting to group automatically? |
| --- | --- |
| Both resting (default) | Main and Navigator |
| Navigator resting | Navigator only |
| Anywhere | Neither character |

For example, choose **Navigator resting** on both accounts to form the
party while your Main is out adventuring and your Navigator is at an inn.
Once your Main reaches a rest area, use the scroll as usual. If either
account runs 1.0.1, plan on both characters resting for automatic grouping.

### Already online?

Changing the rule or reloading does not start another attempt. When your
solo Navigator's settings and location allow automatic grouping, click
**Request invite** to ask the Main to lead. Enable **Automatic grouping**
on both accounts. The stricter rest rule applies. The Navigator accepts
the matching invitation automatically.

To lead with the Navigator instead, **Shift-click Request invite** or
click **Invite Main** when that label is shown. Accept on the Main.

For example, a solo Navigator can see **One-shot** above **Request invite**.
The top row shows what happens after arrival. The lower row controls who
sends the invitation and disappears once the pair is grouped.

| Navigator panel | What’s happening |
| --- | --- |
| **Auto-grouping...** | The Navigator is trying to group on login. |
| **Requesting...** | The Navigator has asked the Main for an invite. |
| **Invite requested** | Leyliner asked the game to send a direct invite. |
| **Invite pending** | An invitation or reply may still be in progress. |

If **Requesting...** times out, check that your Main is online and review
**Grouping requirements** on both accounts. Leyliner never sends a
direct invitation automatically after a timeout. Wait for the button
to become available before retrying. The 15-second retry delay can
end before the temporary party clears. If you interrupt automatic grouping,
accept any late invitation manually. If Battle.net cannot identify the
pair, use the game's party controls.

Both characters must still rest to travel. Grouping never casts the
scroll, accepts the summon or logs a character out.

## Find a destination

On the Main, open **Destinations → Explore** and search for a place such as
**Stratholme**. Choose an entrance first if prompted.

- **Closest existing Navigator** uses a saved position. Check the age of
  that report. The character may have moved since then.
- **Suggested new Navigator** shows a resting location where you could
  station another character. It does not create a registration.
- **Starting points** compares straight-line distances. Click a name or
  map pin to highlight it for ten seconds. Mountains, detours and transport
  can change which trip is fastest.
- **Coverage** counts destinations within 1,000 yards in a straight line.
  **Planning** compares potential placements for one new Navigator at a time.

### Where to put the next Navigator

Open **Planning** to see how one more Navigator could improve coverage.
In this example, Aerie Peak ranks first. Click a location’s pin to see it
on the map. The points depend on your network and the ranking mode.

![Planning ranks Aerie Peak, Theramore Isle, Southshore and Gadgetzan in this example](images/planning.png)

### Save a personal destination

To keep your own destination, choose **Quick save**, enter a name and use
**My location**, **Coordinates** or **Pick on map**. In the picker, choose
a point and click **Use location** to return to the draft. Click **Save
destination** to keep it account-wide. Cancelling the picker leaves the
draft available.

## Choose what to keep

On the Main, **Settings → Travel** has two options enabled by default.

| Setting | What turning it off does |
| --- | --- |
| **Remember Navigator positions** | Hides saved coordinates and stops recording new ones. Place names still update. |
| **Rested location learning** | Pauses learning one resting spot per Navigator. Learning also requires position recording. |

To clear a Navigator's last place, coordinates and learned resting spot,
choose **Navigators → Manage → Forget location**. The registration remains.
Use **Settings → Map** to change marker visibility without clearing data.

**Statistics** counts a journey when the Main successfully activates
Liminal Passage, even if you decline the summon. **Settings → Travel
history → History retention** keeps the newest 100 entries by default.
Reducing the limit removes older rows after confirmation and preserves
totals. **Reset statistics** clears this character's history and totals.

## Returning players

**Already using a released Leyliner version?** For future updates, close
both clients, back up your current saves and follow the release notes.
Open `/ley` after updating and check the existing links before travelling.
A new character without a link on an initialized account can go straight
to [registration](#register-a-navigator).

### Missing or blocked saves

If you expected existing data and see a first-install prompt, **stop before
using init or confirm**. If registration is blocked, keep the current files
and backups intact. Check `/ley status` on each affected account and seek
help before restoring anything. An older copy can undo newer session data.
Share the status message with names and account details removed. Keep your
save files private.

If you deliberately paused registration, first verify that the latest
complete saves are present and only one client is using that account.
Then use `/ley resume` and follow the confirmation prompt. If you are unsure
why it is paused, leave it paused.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| No window opens | Wait until you are out of combat. Try `/ley status` and check chat. Check the addon folder and enabled characters if the command is unknown. |
| Registration timed out or only one side confirmed | Verify both names and the two-person party. Check both registrations. Use **Manage → Retry registration** on the Main if offered. |
| A character changed names | Group the pair and use **Navigators → Manage → Refresh name** on the Main. |
| Travel panel is waiting | Check both characters are alive and resting, the Main has a scroll and the cooldown has ended. Use `/ley show` on the grouped Main to request a fresh status. |
| The panel is in the way | Turn off **Lock travel panel** in Settings, drag the dotted handle and lock it again. |
| Messaging is unavailable | Check that both characters have Leyliner enabled and no conflicting addon is active. If the saves are in order, reload the interface. |
| A link needs removing | **Manage → Remove registration** removes the link only on the current account. Review the other account separately. |

If you still need help, [open a GitHub issue](https://github.com/flowgon/Leyliner/issues). Include the
addon version, what you expected and the steps that led to the problem.
Remove private details and keep your saved files off GitHub.

[Back to the Leyliner overview](../README.md)
