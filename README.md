# Arn-VS-Barrett

A 2D fighting game that runs in the browser. Twenty fighters, each with a special move, an ultimate, a finisher, cutscenes and their own voice. There are ten arenas to pick from, and every fighter has their own victory scene.

## Play

Open `index.html` in any browser. Everything is inside that one file. On a phone, turn it sideways and use the on-screen buttons.

| | Player 1 | Player 2 |
|---|---|---|
| Move | A / D | Left / Right |
| Jump | W | Up |
| Block | S | Down |
| Punch | J | U |
| Kick | K | I |
| Special | H | Y |
| Ultimate (full meter) | L | O |

Every knockout ends with the winner's finisher.

On phones and tablets, slide your left thumb to move, flick up to jump and hold down to block. The attack buttons are on the right.

P pauses and M changes the sound. The controls and combo list are under How to play on the title screen.

## Skins

Every finished match earns coins: 60 to 100 for beating the computer, 200 to 250 for winning online, and a little for losing. Three daily quests and two weekly quests pay extra. A crate costs 1,000 coins and holds one of more than 100 skins (common 55.9%, uncommon 25%, rare 10%, epic 9%, mystic 0.1%). Extra copies can be traded, or sold for coins. Skins only change how a fighter looks, and nothing can be bought with real money. Epic pulls show on the chat board, and mystic pulls show to every connected player.

## Accounts

Accounts are optional. Guests save on their own device; players with an account can log in anywhere. An account is a username and a password, with no email or real name, and it can be deleted from the profile window. Supabase stores the passwords and player data. The server counts coins and rolls the crates for accounts, and `supabase/` holds a copy of the server code. The address and key inside the game are the public ones.

## Friends, messages and trades

Accounts can add each other as friends, and only friends who both agreed can message. Friends can see when each other is online and invite each other to a fight. Messages are erased after 30 days, links and phone numbers are refused, and anyone can block or report. The owner of the game can read messages. Accounts with 10 finished matches can trade skins. The server makes the swap, and both sides have to agree. The shop shows how many of each skin exist across all accounts.

## The Tower

A climb for one player with one life. Health carries over between floors, enemies get tougher, and Arn is the boss of every 10th floor. Accounts get a place on the weekly and all-time boards.

## Combos

Five combos work for everybody, the newest being LEG SWEEP (kick, punch, kick). Every fighter also has one of their own: punch, kick, special.

## Daily rewards and mastery

There is a reward every day, and day 7 is a free crate. Every fighter has 10 mastery levels, earned by using them in matches. Level 10 unlocks a solid gold version.

## Daily boss

One giant a day with a health bar shared by every player. Accounts get three tries of a minute each. When it falls, everyone who hit it gets coins.

## Taunts and win dances

Press G to taunt (the face button on phones). Finish it without getting hit and your ultimate charges a little. Win dances play when you win a match. There are 40 taunts and 10 win dances. Buy the one you want in the shop, or open a 600 coin crate for a random one you do not own yet.

Epic and mystic skins have their own walk-in films before a match.

## Play online

Pick **Online** on the main menu. **Quick match** finds anyone who is waiting. **Make a room** gives you a code to share with a friend, who types it in and presses **Join**. Online needs the game to be on a website, and both players need the same version, so refresh the page if it says they differ.

If the connection drops mid-match, both players keep the match and reconnect by themselves. **Test connection** shows what a network is blocking.

Your profile (name, picture, title and level, earned in online matches only) is saved in your browser only. A backup code moves it to another device. Titles are earned by playing online, and secret codes unlock special ones. `tools/make-title-code.js` makes a new secret code; never put the code itself in this repository.

Every online match starts with a ban: both players secretly pick one fighter that nobody can use, with 20 seconds to choose.

The Online menu has a lobby with a player count and a chat board. Messages are filtered for bad words and personal details, and swearing gets you struck down by Arn and kept off the board for a while. Tap a name to challenge or mute someone, and send fighter faces as emotes. Tomo is a scripted chat robot: he answers on the board only when someone speaks to him by name, and has a private tab too. It needs no server: the first player there holds it, everyone else connects to them, and someone else takes over when they leave.

Usernames are optional. Players can send ready-made messages or type. Messages are filtered for bad words, links and contact info, and quick matches also block asking for personal details. You can mute your rival. If someone types something nasty, Arn strikes them down and they lose the match.

The two devices connect straight to each other, so each one can see the other's internet address. Some school and work networks block this.

Quick matches and challenges can be watched live by anyone in the lobby. The lobby passes on the fighters' button presses, so viewers never connect to the fighters. Private rooms cannot be watched.

## Change the game

- `src/game.html`: the game code. Edit this one, not `index.html`.
- `src/faces.json` and `src/voices.json`: the face pictures and voice clips.
- `src/peerjs.min.js`: [PeerJS](https://peerjs.com) (MIT license), which introduces the two devices for online play.
- `src/blocked-words.json`: the chat and username filter, based on [badwords-list](https://www.npmjs.com/package/badwords-list) (MIT license).
- `build.py`: puts them together into `index.html`. Run `python3 build.py` after every change.
- `tools/winrates.js`: makes the computer play itself and prints everyone's win rate.

The voices are computer-generated and are not recordings of real people.

### Keeping online play in step

Both devices run the whole fight themselves and only send button presses, so a match must come out exactly the same on both. In code that affects the fight, use `Math.random()` as normal (online it uses shared dice), and never use the clock, the sound or the screen size to decide anything.

## Tier list maker

https://thetide6767.github.io/Arn-VS-Barrett/tiers/ lets you rank the fighters by dragging them and save the list as a picture.
