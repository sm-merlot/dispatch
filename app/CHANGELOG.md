# dispatch-app

## 0.142.0

### Minor Changes

- 09e22ba: Everyone in a group chat has their own colour: their name, and a tint of their bubbles.
- e619b47: Results of single player games have a button to play the same game yourself.
- 12bd4dc: Rock, paper, scissors has room for everyone in a group. You get a point for everyone you beat.
- 3834895: Live games: go back to your chats and stay in the game and its voice chat. A bar at the top leads back. A live game stays at the top of its chat, with who is in the room, and there is one at a time. Whoever sent the invitation can close the room for everyone, and you can't end up in a room twice any more. During a game you see who is in the voice chat, who is muted and who is speaking.
- bd876fd: Missed the start of a live game? Watch it, join the voice chat, and play along in the next round.

## 0.141.0

### Minor Changes

- 0c3d00f: Turn a game's voice chat into a call with one tap: everyone who is talking comes along, and you can leave the game and keep talking.
- 046730c: Call a whole group, with sound or video, for up to five people at once. Everybody's device rings, and who missed it can join later from the chat. See everyone side by side, or tap somebody to have them large; otherwise whoever speaks comes to the front. Everyone in the group needs this version.

## 0.140.0

### Minor Changes

- ecf2116: Your devices keep each other complete: once a device has got your messages from another, the two compare once a day and send each other what is missing, also old photos and videos when you're on Wi-Fi. What you deleted on one device stays deleted there. And when a new device asks for your messages, your other devices get a notification.
- 6bf22fa: A new phone or computer gets your older messages from your other devices. Sign in there, open Dispatch on a device you already use, and tap Send. Old photos and videos follow when you're on Wi-Fi. In Settings > Backup and storage you can choose to send them automatically, or get messages for a device that misses some.
- f91ad56: Play a game during a call: tap "Play a game" in the call and choose one. The other person is asked right there, and joins with one tap. The call goes on above the game, on the speaker, and in a video call you still see them in a small picture that you can move.
- f88f363: Sharing the result of a game for one sends a picture with it: the board of 2048, Snake and Minesweeper, the colours of your guesses for the daily word, and a Sudoku with only the numbers it began with. Nothing in them gives away what others still want to solve.

### Patch Changes

- d5f73ff: A new group is at the top of the chats right away, also before anyone has written in it.

## 0.139.0

### Minor Changes

- a1ca45e: See who has read your message in a group: hold it and choose "Message details". It shows for each person when it was delivered and read. The ticks work in groups too: two when everybody has it, coloured when everybody has read it. It needs this version on the others' devices, and follows the "Read receipts" setting.
  
  A quick answer in a group no longer shows above the message it answers.
- 9625c68: Photos and videos open large before you send them, with a field for a caption. Videos have a speaker button that turns their sound off, and two lines to trim them, with a small preview above the line you drag. Photos can be turned as well, with the button beside the one to crop. In a chat, a video shows what it looks like instead of a black box.

## 0.138.0

### Minor Changes

- 7e62407: On computers too, the buttons beside messages are gone: react, reply and all the rest are in the menu of a right click. With the keyboard, Tab goes to a message, and Enter or the menu key opens it.

### Patch Changes

- bf2d267: A sound that was sent as a file has a button to save or share it, its name above the player, and no speed button: that is for voice messages.

## 0.137.1

### Patch Changes

- 3b66ba8: A sound that was sent as a file shows its file name, in the chat, in the list of chats and in quotes, and still plays in the app. Only recordings are called "Voice message".

## 0.137.0

### Minor Changes

- ecfb5da: Reminders: a list of everything that you or an agent wants to be reminded of, behind the clock button above the agents. When one is due, it starts its agent with the text, tells you with a message, or both: you choose for each. They come once, or every day, week or month. Agents set their own with `session.sh remind` and read the list with `session.sh reminders`.

## 0.136.0

### Minor Changes

- ed45dc3: Press long on a message, or right-click it, for a menu with everything: react, reply, copy, forward, star, edit and delete. On a link it also has "Copy link", for exactly that one. On phones the small buttons beside the messages are gone, so messages have more room; "Select text" lets you copy only a part.

## 0.135.0

### Minor Changes

- 6ff8482: Permission prompts of agents are cards now: what it is for, the command or file, and buttons to deny it, or to allow it once or always. Once answered, only a line is left. Tap it to see the rest.

## 0.134.1

### Patch Changes

- 53315f0: The page of a project opens at once with what was last known, and is read faster. Builds are green when they passed, red when they failed and blue while they run, in every theme.
- 8a2e4e3: How a project is doing is now a small button at the top of its agent's chat. The page it opens has no "Open chat" there: back leads to the chat. On the overview it is only shown, and the times of offline agents line up.

## 0.134.0

### Minor Changes

- 083227a: Pictures and messages of an agent can be forwarded, and others to an agent. Something encrypted can go to a chat that isn't: the app asks first.
- eb16874: The picture of a group, or your own, can be an emoji on a colour of your choice.
- 28f20f4: In a group, type @ to name someone. They get a notification even if they muted the group. In the chat account's settings you can say how you are called: people who have no name for you see that one.
- 754d8c3: 1Password and other password managers suggest your login by themselves when it is saved with the website dispatch.merlot.family.
- aec6375: Password managers such as 1Password can fill in your password when you sign in or change it, and offer to save it.
- 8ddfa9c: The page of a project has a button for each of its websites, and so does the menu in its agent's chat.
- a3fb86a: On Windows you can make stickers of pictures, too. What that needs, 47 MB, is downloaded the first time.
- 80a36c0: On Windows, large videos are made smaller before they are sent, and you can cut a video first.

### Patch Changes

- c991469: Fixed: in rare cases the first message to a device could not be read there.
- ae95ea8: After you change your password, your other devices ask for the new one, and keep their messages.
- 751409f: On Windows you can choose the microphone, camera and speakers for calls in the settings, and try them there.

## 0.133.0

### Minor Changes

- 6f770b4: The page of a project starts with what matters now, as much as fits on the screen: running and failed builds, open pull requests and the current versions. "All" opens a page with everything.
- e3bf881: "Report a problem" in the settings, under About: a file with the app's version, your device and what the app did to stay connected, which you send to whoever helps you, with any app. It has no messages, names or passwords.
- 74a018e: Messages are also sent when you close the app right after writing them, and a notification says so when one could not be sent. On Android, a notification that shows the message text no longer waits for it. When a chat server can't be reached, that stays on screen while it is tried again, the account list shows which one it is, and for a server in a Tailscale network the app asks whether Tailscale is on.
- cf640b9: Dispatch for Windows: an installer comes with every release on GitHub.
- b1bdb98: On Windows the games have their sounds, and the app lock works with Windows Hello.
- bd3b7da: Notifications on Windows. For them Dispatch keeps running, with an icon by the clock, when you close its window, and it can start with Windows. Both are in the settings. Links to invitations open the app there, too.
- 45c18ef: On Windows the app updates itself: when you close it, or when you haven't used it for a while. You can turn that off in the settings.

### Patch Changes

- 7bd5834: After a bad moment of the network, such as leaving the Wi-Fi, the app could stay cut off until it was restarted: messages kept their clock and none came in. It connects again by itself now.
- 77463a8: Windows keeps notifications in its list until you have read the chat, also on another device or with "Do not disturb" on. Clicking one opens the chat even when Dispatch was quit.

## 0.132.0

### Minor Changes

- 1c1ecff: The Board server page shows which of your accounts your agents chat with. The right one is picked by itself.
- 6faeeb8: Files in encrypted chats keep their real names. The name is sent encrypted, so the server can't read it. Both sides need this version; other apps still show a random name.

## 0.131.0

### Minor Changes

- bb3c7a5: Agents can have an account of their own: they stay on their tab while you chat with people from another account. No Alerts tab when your server has no alerts.

## 0.130.0

### Minor Changes

- c34bb8c: Upscale and Extend also work on a photo that is added, before it is sent, and on a picture that is answered.

## 0.129.0

### Minor Changes

- bb7f8da: Extend a picture of the image bot on any side: it fills in what could be there.
- 3299351: Upscale a picture of the image bot, two or three times as large.

### Patch Changes

- a22dbe5: A prompt with a marked area shows the photo behind the mark, also when the photo was sent with it.
- a22dbe5: A reply to a picture in the image bot's chat, also to one of your own, has the brush to mark an area.

## 0.128.0

### Minor Changes

- 16ed7b5: Mark an area of a picture for the image bot: paint over what is to change, and the rest stays exactly as it is.
- 22de60d: The picture options switch between new and edited pictures, so both can be chosen at any time. With editing chosen, a prompt without a picture is not sent.

## 0.127.0

### Minor Changes

- 5755547: A picture that the image bot is making has a progress bar, the time left and a Cancel button, and shows on the bot's row in the list.
- 5755547: A project's page lists the versions of each part, such as the app and its server, under its own heading.

## 0.126.0

### Minor Changes

- 9ea3f9d: "Manage LoRAs" can show those of one model.
- 33fe263: A project's page says which versions a release will publish.

### Patch Changes

- 9ea3f9d: A prompt that was sent shows your own names for its LoRAs and models, as above the message box.

## 0.125.0

### Minor Changes

- b8b263b: A project's page has two or three columns on tablets and computers.

## 0.124.0

### Minor Changes

- 29e9fb7: Pull requests can be merged from a project's page, once their builds have passed, and releases published. Those that change workflows are merged on GitHub.

## 0.123.0

### Minor Changes

- 3b43e92: "Projects" replaces the Agents tab where the board server can read GitHub. Each agent shows the last build of its project, the open pull requests and the newest version, in the list and above its chat. Tap that line for the project's page. General and the bots are at the top, and repositories without an agent are folded away at the end.

## 0.122.0

### Minor Changes

- 5b2a8c0: Video calls use about a third of the data on mobile data, with a less sharp picture. Settings, Chats and calls, "Use less data for calls": never, on mobile data, or always. The other person's app needs this version too, or they still send you the full picture.
  
  The arrow at the top of a call, back to the chats, can be seen on a bright picture too.

## 0.121.0

### Minor Changes

- 422bf71: "Manage LoRAs" in the menu of the picture bot's chat: the LoRAs of all models in one list, also of those that change pictures, with the models that have each.

## 0.120.0

### Minor Changes

- 1674fc6: Small improvements to chats with bots.

## 0.119.0

### Minor Changes

- 80c704a: Picture options: add a LoRA with its link on Civitai, right from the list, and give it a name and a group, or pin it in the same step. It counts for every model the LoRA has a version for.

## 0.118.0

### Minor Changes

- 8b2c7a0: Picture options: LoRAs can have your own names and groups, and be pinned to the top. You can also delete one for good, on the computer that makes the pictures. The bot keeps it, so it is the same on all your devices.
  
  Clearing the chat with the picture bot also sets its picture options back to the defaults.

## 0.117.2

### Patch Changes

- d90247c: A theme that somebody sends is shown as a colour card, not as a small chat.

## 0.117.1

### Patch Changes

- 18d5c9f: Signing in by hand says that your whole address is needed, with the @ and the server, and tells you when that part is missing.

## 0.117.0

### Minor Changes

- 4f0f641: There is a trophy cabinet: open it with the cup in "Your games". It shows your trophies, your high scores and how often you won against each person. Old games count too, as long as they are still in the chat. After a game you are told when you have a new trophy.

## 0.116.0

### Minor Changes

- 304406b: Invitations to live games, and how they went, are in the small game tiles of the chat too.
  
  Too many cooks: each kitchen has up to three stars, and your best is kept for each chat. You see them where you choose the kitchen and in the chat. While you cook, the top shows how many points the next star needs.

### Patch Changes

- b89ce0f: Word by word: OK is a word, in English and in French. So are EMOJI and SELFIE, and in English EW and ZEN.

## 0.115.0

### Minor Changes

- 995e4c6: Draw and guess has rounds: you take turns to draw, and each drawing can be guessed 3, 5 or 8 times before the word is shown. The fewer guesses you need, the more points, and who drew it gets some too. The most points win. Both of you need this version.
  
  Tic-tac-toe, Four in a row, Chess, Battleships, Connect the dots and Word duel can be a match of 3, 5 or 9 rounds, with a winner at the end.
  
  Games are a small tile in the middle of the chat now, from nobody in particular. Several in a row share one: tap it to see them all. It counts who won how often while you go on playing, whatever the game.
  
  Rematch in Draw and guess starts the same game again, not the list of games.
  
  Too many cooks: a yellow frame shows what your cook would pick up or use.

## 0.114.0

### Minor Changes

- 4fdd227: Hangman, Gin rummy, Last card and Rent day are gone for good. In your chats, old games of these show as a line of text.
  
  Android: "Suggest new photos" is gone, and with it the permission to see all your photos.

## 0.113.0

### Minor Changes

- c1c603f: Fewer games to choose from: Hangman, Gin rummy, Last card, Rent day and How well do you know me? are no longer in the menu. Games you have begun go on. Dust-up and Studs up are hiding too, but who knows their classics can find them.
  
  The menu has no Recent section any more.
  
  Draw and guess gives you a word to draw: choose easy, medium or hard.

## 0.112.0

### Minor Changes

- 03b082d: The chat with an agent has "Media, files and links" in its menu too, and each link says what it is about.
- 158b91e: Too many cooks: throw food, and catch it. With food in your hands, the chop button throws it where you look. Whoever stands there with empty hands catches it. Otherwise it lands on a counter, in a pot or on the floor.

## 0.111.0

### Minor Changes

- b5bbc61: Games have sounds: hits and jumps, kicks and the whistle, chopping and frying, cards and pieces. They are silent when your phone is, and your music goes on. Turn them off in Settings, under Chats and calls.
  
  Too many cooks is a real kitchen now. Burgers, burritos, sushi, pancakes and pizza are on the menu, and each kitchen has its own. Pots and pans can be carried around, and food cooks from the first ingredient on. Plates come back dirty, so somebody has to wash up. The kitchen with the conveyor belts is gone, and a diner has opened in its place.
  
  The games in the menu are sorted into Recent, Single player, Turn based and Multiplayer. Those that need somebody else are greyed out among the others.

## 0.110.0

### Minor Changes

- c3652a9: When somebody leaves a live game, loses their connection or presses nothing for 15 seconds, a bot plays for them, with a blinking sign, until they are back. Join in the chat brings you back into a game that is still going

### Patch Changes

- 637ea20: The keys of the word games have the same shape in English and French, and the grid is in the middle

## 0.109.0

### Minor Changes

- ce01b22: Live games with friends start in a lobby: see who joined and who they play as, add bots with a character and a name, and go when everyone is ready. Single player modes are in your own chat and under "Play alone"

### Patch Changes

- ce01b22: The gnome casts his fishing line properly

## 0.108.0

### Minor Changes

- 1c8ac58: Live games can be played with a controller, on iPhone, iPad, Android and Mac
- 1f4a566: The chat with yourself has your name: "Your name (You)" instead of "Note to self"

## 0.107.0

### Minor Changes

- d755159: Solitaire, turning one card or three, and Sudoku: one a day that is the same for everyone, and more in three levels
- a92f3ec: Games for one: a daily word that is the same for everyone, Minesweeper, 2048 and Snake. They are under "Play alone"

## 0.106.0

### Minor Changes

- 50c7214: Play alone against the computer: easy, medium or hard, in ten games from chess to word by word. Agents that play chess see what each move leads to

## 0.105.0

### Minor Changes

- cc3d606: A lock in the message field says whether a chat is encrypted. Tap it to learn more

### Patch Changes

- 77b657d: Fewer explanations in the privacy and encryption pages

## 0.104.0

### Minor Changes

- b060fbf: Shorter and clearer texts in the whole app. Details, such as what usage statistics contain, are behind an info button

### Patch Changes

- b060fbf: With "Online and typing" off you no longer see when others are typing, as the setting says
- b060fbf: Word duel: a clear "Guess" key where Enter is, tap a letter to take it out, and always one word a game

## 0.103.0

### Minor Changes

- 099607d: "Your games" has a button to play alone

## 0.102.0

### Minor Changes

- 052dfe0: Last card: one tap plays a card, a colour is chosen below your cards instead of on top of them, and "Last card!" is said after the card, with a button of its own. After three seconds the others can catch whoever forgot

### Patch Changes

- e39be00: Word by word fits into its place above the chat, without scrolling

## 0.101.0

### Minor Changes

- b4be9de: The invitation to a live game becomes its scoreboard: who won how often, and how the last one ended

## 0.100.0

### Minor Changes

- 0f88704: More games to play with bots and agents: rock, paper, scissors, connect the dots, word duel, word by word, gin rummy and last card. When a move of theirs does not count, the app tells them

### Patch Changes

- a7c5253: When a game cannot be played because the apps have different rules for it, it says who has to update. Games that take turns check that now as well

## 0.99.0

### Minor Changes

- c98e00e: Live games are set up one step at a time: who you are, with the chosen character big and with its strengths, how you want to play, and then the rest. The game remembers who you were last, and Too many cooks and the party games don't ask for it
- e71b2b6: Talk while you play: turn on the microphone in the waiting room of a live game, and hear everybody else who did, also during the game. The sound goes straight from phone to phone

### Patch Changes

- 8c97773: Live games are no longer offered in chats with bots and agents, who cannot play them

## 0.98.0

### Minor Changes

- 8ea18f7: Studs up plays better: whoever you steer turns at once and goes exactly where the stick points, there are buttons to sprint and for a lob, and a pass gets stronger the longer you hold it. The pitch is bigger, a small map shows where everybody is, and the computer is easier to beat

### Patch Changes

- efbd4cd: In "Note to self" and with an agent, the list of games also shows those that need other people, greyed out.

## 0.97.0

### Minor Changes

- 33d2cd0: The settings have pages: appearance, notifications, privacy, chats and calls, server, about. Beside the list on a tablet or computer. Their texts are shorter. Under Privacy there is a link to what happens with your data, where the chat server has such a page.

## 0.96.0

### Minor Changes

- 755788d: Invitations open in the app: choose a name and a password there, and you are signed in. Links to a group and for a new password work the same way. You can delete your account in the app, and report people and messages. The games to choose from are square cards now. The source code is linked in Settings.

### Patch Changes

- 0f1c727: The pass button in Studs up says the right thing in every language, and the newest texts are there in Platt too.

## 0.95.0

### Minor Changes

- 06b9954: Dust-up has a block button. Held, it puts a bubble around you that gets smaller with every hit, and leaves you dizzy when it bursts. With a side it is a roll, in the air a dodge, and together with hit you grab somebody, also through a bubble, and throw them where the stick says. There may be more to it than that.
- 06b9954: Studs up is clearer and fairer. A pass goes where the stick points, for the keeper too, and dots, a ring and an arrow show who gets it. When a keeper has the ball the others go back, and who has just got the ball can’t be tackled for a moment. The computer is slower and tackles less, on every level but the last. A big arrow floats above the one you steer, the buttons say what they do right now, and signs show who is slow, fast or dizzy.
- ee98f59: Cups in Studs up: wood, bronze, silver, gold, diamond, and the Dispatch cup, each harder than the one before. Five matches against five teams with a table, and the best two play the final. Every captain has a team with a name of its own, and an arch-rival who waits in the end and has a lot to say. Who wins a cup opens the next one, and a cup goes on where you left it.
- f791a1b: In Studs up a team is now a captain and two mates. The captain is one of the characters, and alone has a skill and the super goal. The mates are what lay about on the training ground: a sock that is fast and falls over, a slow bucket whose tackles hurt, a cone that nobody pushes aside, a duck that lets the ball fly anywhere, a cactus that takes who tackles it down too, and a spring that passes high over everybody. The skill button makes them pass to the captain.

## 0.94.0

### Minor Changes

- e98e92b: Six new characters from Asia, in all the games:
  
  - Shizi, a dancing lion from China with two people in it: throws firecrackers, and its back half can go and fight on its own.
  - Dokkaebi, a goblin from Korea: puts on its hat, and nobody sees where it strikes.
  - Bagh, an Indian tiger with a cricket bat: everything thrown at it comes back faster.
  - Tuk-tuk from Bangkok: honks, runs you over and leaves its smoke behind.
  - Phở, noodle soup from Vietnam: pulls you near with a noodle, then the broth boils over.
  - Durian from Malaysia: spiky and smelly, and whoever hits it is hurt too.
- b44c87f: Five new characters from western Europe, in all the games: Tripel, the Belgian beer that shoots its cork and rolls barrels; Klomp, a Dutch clog that flies on windmill sails and lets the sea in; Fiets, a bicycle without brakes that plants tulips; Bath, a Roman bathtub with a giant rubber duck; and Pie, who flings pea soup.
- 0026db1: Five more characters from Europe, in all the games: Mélusine, the mermaid of Luxembourg, who catches you in a bubble; Freya, goddess of love and war, with a cart pulled by two cats; Moka, the coffee pot that boils over; Toro, a bull with one idea in its head; and Nata, a custard tart that calls the tram.
- 580fc19: Dispatch speaks German: all of the app, the quiz questions, and the emojis are found by German words. On a device set to German it does so by itself; Settings, Language has the choice.
- 844683e: Kiwi, from New Zealand, in all the games: kicks an oval ball that bounces wherever it wants, tackles, goes up on a bungee cord as it can't fly, and lays an egg that breaks under whoever steps on it, or hatches.
- e98e92b: In Studs up every character is now better at something: faster, a harder shot, shots with a curve, a ball that sticks to the foot, tackles from further away and more. The choice says at what. And once in each half a golden crate lands at the edge of the pitch: for ten seconds your skill is a super one, reaches further and is back at once.
- 66ccd81: Six new characters from the rest of the world, in all the games: Nessie, who dives and comes up below you; Medusa, who turns you to stone with a look; Yaga, the hut of a witch on the legs of a hen; Daruma, the doll from Japan that always gets up again; Piñata, who throws sweets at whoever hits it; and Poutine, with a snowball that grows and grows. All of them speak Platt, too.

## 0.93.0

### Minor Changes

- 4519ed6: Special to the side and special up look like something in Dust-up too. Kip climbs a tree that wasn't there a second ago, Twinkle rides a rainbow, Faïence flies off on a saucer, Dot is served from below, Brick swings a wrecking ball and has a crane, Zwerg pushes a wheelbarrow full of flowers, and Graoully leaves a trail of fire.

## 0.92.0

### Minor Changes

- 0499601: Special with down is something of its own for every character in Dust-up now. Twinkle calls a star down from the sky, Gruyère rolls a whole wheel of cheese across the stage, Baton goes up on the Eiffel Tower, Shiraz makes it rain wine, a little one hops out of Roo's pouch, Zwerg has a friend who explodes, Cigo calls the family, Pretzel ties you up, and Dot serves balls that bounce. Brick makes the ground shake, Graoully leaves it burning, Faïence leaves pieces lying around and Blob slime. And Platt knows the games too.

## 0.91.0

### Minor Changes

- 5c5f021: Characters can have nicknames. Give them one where you choose who you are: it floats above them in all four games, and everybody who plays sees it.
- 5c5f021: The app speaks Platt, the one of the Moselle: choose it in the settings, under Language. Everything but the games is translated so far, and what is missing is shown in French. It's a first draft that somebody who grew up with it still has to read.

## 0.90.0

### Minor Changes

- 981869d: Five more characters, from both sides of the Rhine. Pretzel throws salt and ties you in a knot. Zwerg, a garden gnome, reels you in with its fishing rod and then stands so still that it hardly feels a hit. Cigo, a stork from Alsace, jumps three times and drops babies in bundles. Graoully, the dragon of Metz, breathes fire. And Faïence, a plate painted by hand, hits harder than all the others and flies farther than all of them: one sees how often it was hit by its cracks. All are in the four games, with skills of their own, and the choice of characters is in even rows.

## 0.89.0

### Minor Changes

- 00b76c4: Four new characters in all four games, two from Australia and two from France. Roo, a kangaroo with a boomerang that comes back; Kip, a koala who drops on you from above and naps until it feels better; Gruyère, a cheese that thinks it is an emperor and leaves its smell hanging in the air; and Baton, a very proud baguette that is its own sword and throws croissants. Each has its own moves in Dust-up, its own skill and super goal in Football, and something it is good at in the kitchen and the party.
- 27c842b: Studs up: the keepers are nobody of the eight any more. In both goals stands a fridge, because it keeps things. Where you choose who you are, it says who that is.
- f3f20d1: Places from Australia and France. In Dust-up one can fight in the outback, where a whirlwind comes by and throws everybody up, or over the roofs of Paris, with a balloon to stand in. Two new kitchens: a barbecue where a bird steals what lies around, unless somebody chases it away, and a boulangerie where the whole street comes for bread at the same time. The baguette hits with its crusty tip, and others eat that first. Who comes near the cheese smells of it for a while, and can hardly run. And two backgrounds for chats, Outback and Paris.
- bc0b7b6: Two more characters. Digger, a wombat: turns its back on you and fires cubes, which lie around until somebody stands on them, because cubes don't roll. It also digs itself in, and comes up below you. And Shiraz, a glass of red wine that is French and Australian at the same time, with corks on its hat: whoever gets a splash mixes up left and right for a while. Both are in all four games, with skills of their own.

### Patch Changes

- b282012: Games on a computer show which keys to press, in place of the stick for the thumb.

## 0.88.0

### Minor Changes

- ec99e8c: The eight are somebody now, in all the games: a boxing tennis ball, a slice of pizza with a rapier, a grumpy brick, a plank that is a lumberjack, a spinning top that can't stop dancing, a donut with a lasso, a tree-top pop star, and a jelly out of a laboratory. They have arms and legs, and wear the colour of who plays them.
  
  Dust-up: smash attacks. Flick the stick and hit at the same time, and hold it to charge: slow, but that's what sends them flying. With the direction held it stays a quick hit. And everyone has another special to the side, like Plank's flying axe and Hoop's lasso.

## 0.87.0

### Minor Changes

- ea8f770: Studs up: super goals. With a full star, hold the shot: time stands still while you wind up. Let go when the needle is in the middle and up to six balls fly at the keeper, one after another. The other side taps each one as its ring closes. The better the wind-up, the more balls and the less time to save them, and each one that gets through counts. Every shape has its own twist.

## 0.86.0

### Minor Changes

- 7b7d897: Dust-up: every fighter fights in its own way now. Each has its own four hits: Spike fences, Brick swings slowly and hard, Whirl hits again and again, Hoop pulls you near, Blob stretches. Hold the special to charge it, up to nearly twice as strong.
  
  Dust-up: everyone has their own way back to the stage, from a rocket to a balloon, and gets hold of the edge when they fall past it. Jump, climb up or hit from there.
  
  Party games: each shape dashes differently. Dot the furthest, Brick can't be knocked about, Hoop goes right through everybody.

## 0.85.0

### Minor Changes

- 083d0f2: Studs up: only the keeper may be in the box, and you decide where they play the ball. Alone in a team you play all of it: you are always the one with the ball. Each shape has a skill of its own, and a full shot with a full star is the super shot.
  
  Too many cooks: five new kitchens, from a rocking ship to a madhouse, or a surprise. Every cook is good at something else. A door that shuts on you pushes you out instead of holding you.

## 0.84.0

### Minor Changes

- 7275b75: To try out: Party games. Six quick ones in a row for up to eight: Hot potato, Wet paint, Thin ice, Pennies from heaven, Shove off and Red light. Studs up is now seen from behind your player, looking up at the goal, with the crowd around the pitch.

## 0.83.0

### Minor Changes

- 3abee44: To try out: Studs up. Football, four against four and no referee, with crates full of tricks and a super shot for each of the eight shapes. Alone, or up to six together. A very quick tap on a button now always counts in the fast games.

## 0.82.0

### Minor Changes

- 861e8d0: To try out: Too many cooks. Chop, cook and serve against the clock, alone or with up to eight in the same kitchen, each on their own phone.

## 0.81.0

### Minor Changes

- d7c20de: Dust-up against each other: up to eight people, each on their own phone. Tap "Against each other" and everybody in the chat can join.

## 0.80.0

### Minor Changes

- 231da8f: Dust-up alone: send a sandbag flying in Long shot, break ten Targets as fast as you can, or stand against The horde. Your best with each fighter is kept, and a result shared in a chat goes into its table of the best.
- 5be6723: Dust-up has eight fighters now, each with two special moves of their own and a weakness: Plank topples like a tree, Whirl is a spinning top, Hoop throws a ring that comes back, Twinkle jumps four times, and Blob melts into a puddle.

## 0.79.0

### Minor Changes

- f1d591a: To try out: Dust-up, a fight on a stage in the sky. Choose one of three fighters, hold the phone sideways, and knock up to seven computer players off. The more somebody is hurt, the further they fly. For now against the computer, later against each other.

## 0.78.0

### Minor Changes

- 0373392: A new game for two to six: Rent day. Buy streets, build houses, trade with each other, and have the others pay. The rules are yours to choose: how long it goes on, the money at the start, auctions, whether fines wait in the park, and double for landing right on the start line.
- fe55879: The app counts how often things like stickers, calls and games are used, and sends the numbers once a day: only the numbers, with no names, no chats and nothing that was written. In the settings it can be turned off.

## 0.77.0

### Minor Changes

- 97341c5: In what an agent did: a picture it looked at shows as a picture, subagents that ended leave the list after an hour, and a task in the background that was stopped no longer looks as if it still ran.

## 0.76.0

### Minor Changes

- cddf94f: All your games in one place: the controller button above the list of people shows those that go on in any chat, the ones waiting for you first. A chat with a game has a small controller in the list, coloured when it is your turn, and from an open game you get to the others in that chat. The list of games to begin is in groups now, with those you played last on top.

## 0.75.0

### Minor Changes

- f8a1e0d: Three quick games. Connect the dots: draw lines, close boxes, steal them from each other. Word duel: everyone guesses the same five-letter word, in English or French, and compares the coloured squares afterwards. And rock, paper, scissors, where all throw at the same time, with a lizard and an alien for who wants them.

## 0.74.0

### Minor Changes

- 59c59ee: Two card games. Gin rummy, for two. And Last card, for two to six: match the colour or the sign, get rid of all your cards, and don't forget to say when only one is left. The rules are chosen at the start.

## 0.73.0

### Minor Changes

- 9038a82: A new game, Word by word: lay words that cross, for two to four people, in English or French. The rules are chosen at the start, and everyone sees them.

## 0.72.0

### Minor Changes

- Dispatch speaks French, games, quiz questions and emoji names included. It follows the language of the device, or what you choose in Settings, Language.
- 0b52ab2: Invite a whole group with one link, under Accounts: people make their account with it and are in the group from the start.
- bd07e53: Stickers: pick a photo and the device cuts out who is in it. They are next to the emojis and GIFs, and one that somebody sent can be kept.

## 0.71.0

### Minor Changes

- 8626226: A new game, "How well do you know me?": both answer ten questions and guess what the other says, then the answers turn over one by one. Six sets of questions to choose from, or write your own.

## 0.70.0

### Minor Changes

- 56f609a: Block people: no messages, calls or requests from them any more. In the menu of a chat and on a request; Settings shows who is blocked.
- 782eb1e: A button in the chat opens the game that is going on, and one on the emoji page brings the keyboard back.

## 0.69.0

### Minor Changes

- 42c4f5a: Notifications also with other people's chat servers, if they support push notifications. They say that there is something new, not what.

## 0.68.0

### Minor Changes

- 1f0d757: GIFs: the key for GIPHY comes from your chat server, or enter your own in Settings.
- 1f0d757: Works with more chat servers: one that is at another address than its domain is found by itself.
- 0287239: Android: Dispatch gets its own updates from GitHub now, no longer from Docker Hub.

## 0.67.0

### Minor Changes

- d62e198: Change your password in the app: Settings, Chat account. Whoever runs the chat server can invite people with a link, lock or delete accounts, and help with a forgotten password.
- 7426ad6: Show your screen in a call: all of it or one window from a Mac, the whole screen from an Android phone. On every device, what the other shows can be enlarged with two fingers.

## 0.66.0

### Minor Changes

- d3bfad5: Games are livelier: ships explode and sink, chess pieces glide and jump, discs bounce and smile when they win, and drawings draw themselves.

### Patch Changes

- 832c02d: An assistant on a model of your own can play games, and is not asked to vote in a poll.

## 0.65.0

### Minor Changes

- c1ec6e7: Share pictures, files, links and text from other apps to a chat on the iPhone, the iPad and the Mac: choose Dispatch in the share menu.
- 858806a: Battleships, with people and with agents: place your ships, then take turns to shoot.
- 1fb49ef: How an agent wrapped up is a quiet line in its chat and in the list of agents, instead of a message. It needs the newest servers.

## 0.64.0

### Minor Changes

- eeccec1: A chat's theme can be changed for that chat alone, without a name. Add it to your themes later to use it elsewhere. The preview shows buttons, the bar at the top and the field to write in.
- 2b48469: Games have the colours of the chat's theme, and your pieces that of your bubbles.

### Patch Changes

- eae47de: A game's board in the chat no longer draws itself again when a new message arrives.

## 0.63.0

### Minor Changes

- e15c7dc: Any theme can be shared, also one that is not in your list, and from a chat it goes straight to that person. Eight new motifs: recycling, charts, brass, documents, folders, popcorn, speech bubbles and servers. Or choose any emojis as the motif, up to five, drawn in one colour. The other motifs have more different drawings, in different sizes.

### Patch Changes

- 639d868: Calling one of your own accounts from another works when both are on the device you call from.

## 0.62.0

### Minor Changes

- 16eab99: Two accounts in one app. Add another one at the top of the settings, and go from one to the other there, or by holding the settings button. Notifications and calls keep coming for both and say which one they are for. Each account has its own themes, muted chats and board server.

## 0.61.0

### Minor Changes

- e8bddff: Games in your chats: tic-tac-toe, four in a row, chess, hangman, and draw and guess. Start one with the + button. The board opens beside the chat, or on top of it on a phone, so you can keep chatting while you play. You can also challenge an agent.

## 0.60.1

### Patch Changes

- 3505bc6: Editing a theme is easy to find again. The Theme page has an Edit button for whichever theme is chosen, also in a chat with a theme of its own, and "Manage" has one for each of your themes.

## 0.60.0

### Minor Changes

- e74affc: When you make a theme, the backgrounds that go well with your bubbles come first, and the bubbles that go well with your background.

### Patch Changes

- 09b965b: A blue background: Blue sky, with clouds.

## 0.59.0

### Minor Changes

- 58005a1: Edit a message to an agent as long as it isn't done with it: hold the message and choose Edit. Messages to people can be edited for 24 hours.
- 7a0db50: Eleven more motifs for the background of a chat: music notes, cats, birds, film, cameras, paint, kitchen, tools, houses, cross-stitch and ticks.
- 85f2958: Themes, and the parts to make one from, fill the page instead of a row. Your own themes have a place to themselves and a page to manage them, with where each is used. A theme that you use from a chat is no longer added to them, and one that you delete stays where it is used.

## 0.58.0

### Minor Changes

- 9ab1268: On the iPad, drag pictures and files from another app into a chat to add them to your message.

### Patch Changes

- aeaf4c2: The questions of an agent have the colours of the chat's theme.

## 0.57.0

### Minor Changes

- 7116879: Your themes, and which chat has which, are the same on all your devices. Light or dark is still up to each one. Share a theme you made with others: they see it in the chat, and can use it with a tap. Agents can send themes too.

## 0.56.0

### Minor Changes

- 05ee172: Backgrounds have motifs: little trees, leaves, flowers, moons, clouds, snowflakes, paw prints, fish and more, to choose apart from the colours in a theme of your own. Most of the ready themes have one too.

## 0.55.0

### Minor Changes

- b74c4f4: "Look" is now called "Theme", and you can make themes of your own there, with a name, for all chats or for one. There are fourteen more bubble colours, ten more backgrounds, and five fonts for messages to make them from. A chat with a theme of its own shows it in the list.

## 0.54.0

### Minor Changes

- 875adf4: Messages no longer disappear by themselves: that option is gone from the menu of a chat. Those still here stay.

### Patch Changes

- 15834ca: The bar at the top of a chat no longer flickers when the emojis open.

## 0.53.0

### Minor Changes

- 170895c: GIFs beside the emojis: those trending, or searched for with Enter. A tap sends one, holding it shows it larger. They come from GIPHY, which sees the IP address of those who look for one or are shown one.

## 0.52.1

### Patch Changes

- 1511d8f: The text field no longer jumps when the keyboard comes back in the place of the emojis.

## 0.52.0

### Minor Changes

- 205da98: Five more themes: Ocean, Forest, Nordic, Candy and Mono. The bubbles' colours and shape and the background can be chosen on their own, and each chat can have its own look, from its menu.

## 0.51.0

### Minor Changes

- What changed in each version of the app and the servers can be read in the settings: tap a version.
- 63c3157: On a tablet the list of agents has a fixed width: both columns beside a chat, one when the details are open too. The line to drag is only there on a Mac.
- 80e511d: Pictures from the pictures bot have buttons to make them again: with the options chosen now, with the same seed, or with the settings they were made with.
- 122027e: An agent's questions come as a card above the text field, with the choices to tap and room for words of your own. A message written instead calls them off.

## 0.50.0

### Minor Changes

- 2b6be54: An agent's details always open beside its chat on a tablet or a Mac. The list gives way to them, and a Mac's window makes itself wider for them and goes back when they are closed. They go with the chat when you pick another agent.

## 0.49.0

### Minor Changes

- bee32c2: On a Mac the sound, microphone and camera for calls can be chosen in the settings too, and tried: a sound, how loud the microphone hears you, and the camera's picture.

## 0.48.0

### Minor Changes

- 43bea8d: While an agent works, a line above the text field tells what it does now. Tapped, it shows the agent's steps, what runs in the background and its subagents, each with its output, and a button to stop it: beside the chat where there is room, else on a page.

## 0.47.0

### Minor Changes

- f6f4e45: "again" to the picture bot goes with the options chosen now, those for new pictures or for changes as the repeated picture needs. "again same seed" leaves out a chosen seed.
- b15751b: In a call you choose what to hear, speak and film with: on a phone or tablet the headset, the phone or the speaker, on a Mac also the microphone and the camera, which it keeps for the next call.

## 0.46.0

### Minor Changes

- d7ee142: Places open on a map in the app: a live location moves on it, with the picture of whoever shares it, and so do all others in that chat. The map is OpenStreetMap's, fetched through the board server, which keeps the pieces: so OpenStreetMap sees none of the devices.

## 0.45.0

### Minor Changes

- f20de87: iPhones and iPads ring for a call with the system's own call screen, also when they are locked or the app is closed. This needs the board server of the same release.
- a769dc3: The emojis open in the place of the keyboard: the chat and the text field stay in sight, several can be chosen, and there are a delete button and a row of kinds to go to. One that is held grows on its way to its place in the chat, and slides in when it is let go.

### Patch Changes

- a769dc3: Fixed: a big emoji could vanish once it stopped wiggling.

## 0.44.0

### Minor Changes

- aa20050: Your devices have names, such as "Google Pixel 8", and say when they were last used. A tap renames one. Only your own devices see this.
- c26a435: Links to people and groups come with a preview: the page's title and picture. The sender's device looks at the page and sends it along encrypted, so reading a message contacts no site. It can be taken away before and after sending, and switched off in the settings.

## 0.43.0

### Minor Changes

- 1b5ceda: Android: a video call stays in a small window while you use another app.
- 5f1f985: Groups can have a picture. Whoever made the group sets it under "People in the group".

## 0.42.1

### Patch Changes

- 7481872: A forgotten call ends by itself after 12 hours.
- cbde566: Calls can use a relay that the chat server names, for networks that block direct connections.
- c1d3228: Prometheus can see which versions of the app and the servers are in use.

## 0.42.0

### Minor Changes

- 0ad8765: Video calls. Start one with the camera button above a chat, or turn the camera on during any call. The button on your own picture switches to the other camera, and a tap on theirs hides the buttons.

### Patch Changes

- 4a5ed94: Notifications stay when you open the app, until you open the chat they are about.

## 0.41.0

### Minor Changes

- 2ab51ac: On Android a call rings like a phone call, also when the app is closed or the phone is locked: with your ringtone, and buttons to pick up or decline. During a call the screen goes off at your ear, and the call goes on when you leave the app.

## 0.40.0

### Minor Changes

- 059c8ec: After a call there is a line in the chat: how long it took, or that it was missed or declined. Tap it to call back.
  
  When nobody picks up you can leave a message: speak after the tone, and it arrives in the chat as a voice message.

## 0.39.0

### Minor Changes

- 9dc820b: On Android the app can update itself: switch it on once in the settings, under Versions. It then gets new versions over Wi-Fi and installs them while you aren't using it.

## 0.38.1

### Patch Changes

- cd5ab2c: An offline agent whose chat gets a new message comes to the top of the offline ones.

## 0.38.0

### Minor Changes

- 8d7d9a1: Call someone from their chat, or your own other device from your chat with yourself. Only sound for now, with Dispatch open on both sides and both on the same network. The sound goes straight between the two devices, encrypted.

## 0.37.0

### Minor Changes

- bf2babb: Choose which part of a photo becomes your picture: move and zoom it in a round frame. Tap a picture that waits to be sent to crop it, draw on it, or add arrows and text. Videos can be cut before they are sent, and their sound taken away.

## 0.36.0

### Minor Changes

- 9fcf023: Big emojis: hold one in the emoji picker, in a chat with a person, and it grows until you let go. It arrives large and with a wiggle, tap it to see that again. Messages of only one to three emojis are shown bigger too.
  
  Confetti falls for a message with 🎉, and hearts for one with a heart. Reactions pop when they land.

## 0.35.0

### Minor Changes

- 57f9009: Themes: Aurora, Paper, Terminal and Sunset beside the Classic look, each light and dark. Choose one under "Look" in the settings, where you can also set light or dark yourself.

## 0.34.0

### Minor Changes

- 7e9758b: Wrap up several agents at once: long-press one in the list, tap the others, then "Wrap up".

## 0.33.1

### Patch Changes

- 72511f3: General's card has the same colour as the other agents' cards.

## 0.33.0

### Minor Changes

- de5bc1a: Images can show a picture while it is being made: choose in the picture options after how many steps. It appears once the picture bot can do it.

### Patch Changes

- cb3029d: Images and the agent on the local language model keep their time in the list of agents when their chat is cleared.

## 0.32.0

### Minor Changes

- f0c9486: Settings shows the agent server's version, and when a newer one is out.

## 0.31.0

### Minor Changes

- 5586f7a: An agent on the local language model is shown among the agents. Its chat is encrypted, and its questions have Yes and No buttons.

## 0.30.0

### Minor Changes

- 8e570a0: Messages show Markdown: **bold**, ~~struck out~~, headings, lists, quotes and named links, from agents and people. A reply to an older picture of the picture bot works, also after the bot forgot it.

## 0.29.0

### Minor Changes

- 3ee1082: Picture options with many LoRAs: the page shows the chosen ones, and "Add LoRAs" opens a list with a search box, in groups like Photo, Film and Style.

## 0.28.0

### Minor Changes

- a1022f1: - Someone's new device gets your messages at once, and the chat says so: "Ana has added another device". Until now, new devices were left out once you had verified one.
  - The devices of a person have switches for who can read what you write, with one for all of them. All are on by default.
  - Messages keep the server's time, so one that reaches a sleeping phone late no longer lands below its answer.

## 0.27.0

### Minor Changes

- 6774ea4: "Wrap up" in the menu of an agent's chat: it saves its notes and closes, after what it is doing now.

## 0.26.0

### Minor Changes

- 354f918: Images shows as idle for ten minutes after its work, instead of going offline at once.

## 0.25.0

### Minor Changes

- ed73e6a: Picture options in the Images chat: choose the model, the LoRAs and how strong they are, the size, steps and seed, instead of typing them. The bot tells the app what there is. The choice stays for the next pictures, and shows above the message box and below what was sent.

## 0.24.1

### Patch Changes

- 1d303e9: Images can no longer be removed from the Agents tab by accident: the way back was shown nowhere.

## 0.24.0

### Minor Changes

- 49cbe76: Clear the chat with an agent: its messages and files are deleted from the server and from all your devices.

### Patch Changes

- 15f599b: The picture bot is on the Agents tab, no longer among the people in Chats: busy while it makes a picture, else offline. Its messages are still end-to-end encrypted.
- 4f15e62: A tap on `code` in a line of text copies it.
- fb4b5ec: Offline agents are listed by when they closed, the latest first.

## 0.23.0

### Minor Changes

- 7786dff: Searching the chats filters the list as you type. In a chat, found words are highlighted, with arrows to go through them. Reactions are small bubbles below the message; a tap shows who reacted.

## 0.22.0

### Minor Changes

- 29c2331: Smileys such as :) and :D become emojis as you type them. Backspace right after brings the characters back

### Patch Changes

- 29c2331: Android: a backup or file shared from Dispatch to Dispatch arrives, for example in "Note to self". On a Mac, a file from an encrypted chat can be saved

## 0.21.0

### Minor Changes

- b748956: Note to self: a chat with yourself, encrypted and on all your devices. Press the button to add a person, then "Write a note to yourself"
- b748956: Encrypted messages from before a device was added show as one note, with a button to bring them over from a backup, instead of a line for each

## 0.20.0

### Minor Changes

- a7403ca: Lock the app with your device's fingerprint, face or code: a switch in the settings
- df16ed9: Android: answer a message, or mark it as read, right on its notification
- 796d75a: Play voice messages at one and a half or twice the speed

## 0.19.0

### Minor Changes

- be40296: See when people are online, and let them see when you are typing
- c2f809b: Polls: ask people something with answers to choose from, and see how many chose each
- c55e267: Choose whether people see when you are online or typing, and that you have read their messages
- 2227f67: Large videos are made smaller before they go to a person, so that longer ones fit
- 2539f73: Disappearing messages: choose for a chat that new messages go away after a day, a week or 90 days, for everyone in it

### Patch Changes

- 762beef: Now and then the first message to a new device could not be read, when two devices wrote to it at the same moment

## 0.18.0

### Minor Changes

- b743861: Groups, where the chat server has them: make one from people you chat with, encrypted for everyone in it. With replies, reactions, files and the rest, as in other chats
- b0d53fa: *Bold*, _italic_ and ~struck out~ text in chats with people, a page with a chat's media, files and links, and "Delete for me"

## 0.17.0

### Minor Changes

- aaeec4d: Take your messages to a new phone: Settings, Backup and storage makes a file locked with a password, and adds one on the new phone
- 311ab87: Pin, archive and (on Android) mute chats: press one for a while. Forward and star messages with the button beside them; starred ones show under Search
- aaeec4d: Pictures, videos and voice messages from encrypted chats stay on the device once seen. Before, they were gone when the server deleted them after 30 days

## 0.16.0

### Minor Changes

- 60a6f4b: A new icon: a carrier pigeon
- 2bf9b80: On Android, notifications can show what an encrypted message says: "Show what people write" in the settings, off at first. The phone fetches and decrypts it itself; the server still only knows that there is one
- 5cb6c12: Choose your own picture, under Settings, Chat account. Your contacts see it, and new pictures of theirs show at once
- 5cb6c12: Search people and messages, in all chats or in one

## 0.15.0

### Minor Changes

- 60bff65: Share your live location with a person for 15 minutes, 1 hour or 8 hours, also with the app in the background. The card shows when it last moved and, if asked, how far away they are
- 65fe2e6: Videos play in the app, and photos and videos can be taken from the chat on a phone or tablet
- 685c0c9: Voice messages with people: record with the microphone button, and play them, and other sound files, in the chat

## 0.14.0

### Minor Changes

- 69f91bd: Edit and delete what you wrote to people, also while there is no connection. A deleted message stays deleted on a device that fetches the chat's history
- 8fd7fca: Send where you are: "Location" under the + in a chat. Places people send show as a card that opens in a maps app

## 0.13.0

### Minor Changes

- bd3d864: The encryption page just says the chat is encrypted, with the keys behind "Compare keys" and a warning before the first one is verified. "Your devices" can remove all the others at once

### Patch Changes

- bd3d864: A device removed from "Your devices" while still in use gets encrypted messages again: it also publishes its keys again. "Not connected" shows only after ten seconds of trying

## 0.12.0

### Minor Changes

- 45abc9a: The app works without a board server: sign in with a chat address and password, for encrypted chats with people. Notifications then come through the chat server
- a779e9a: Pictures sent together show as one block. Tapping one opens it large, to swipe through them, look closer, and save or share
- b9361b1: On Android a chat can offer the photo you just took: "Send photo?". Off until you switch it on in Settings, as it needs access to your photos

## 0.11.0

### Minor Changes

- dbba11b: Away from the board server the app shows the agents and alerts it last knew, and the chats work.
- 0d05589: Chats with people are encrypted from device to device, text and files, in the way Conversations does it (OMEMO). Only messages that are not encrypted are marked. Compare keys under "Encryption" in a chat's menu; Settings lists your own devices, where old ones can be removed.

## 0.10.0

### Minor Changes

- 637f825: On a Mac the window opens at the size and place it had when it was closed.
- d52ad44: Settings says whether the app and the server are up to date.

### Patch Changes

- e8f0cf8: The number on the Agents tab no longer counts old chats that are not on the board.

## 0.9.0

### Minor Changes

- 66ec442: Notifications no longer have buttons: tap one to open the chat, and reply or answer a permission prompt there.
- b52db28: Notifications when a person writes, with a switch of their own in Settings.

### Patch Changes

- 01e465c: A tapped notification brings its chat to the front, also with the settings or a menu open.

## 0.8.0

### Minor Changes

- af65101: Chat with people: a Chats tab to add someone by their address, accept requests and write to them. Messages with people are not encrypted yet, and each one says so. On iPads and Macs the tabs are now on the left.

## 0.7.0

### Minor Changes

- f388c19: React to a message with any emoji.
- Share files and text from other Android apps to an agent.
