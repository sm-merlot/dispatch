import 'know.dart';

/// The sets that come with the app: a question a line, then its answers. With *
/// it is one of the two who play. A game takes its questions along, so these can
/// change at any time.
final questionSets = [
  for (final text in questionTexts) QuestionSet.read(text.trim())!,
];

const questionTexts = [_us, _rather, _favourites, _likely, _dreams, _date];

const _us = '''
Everyday us
Who hogs the blanket?|*
Who says sorry first?|*
Who takes longer to get ready?|*
Who is the better cook?|*
Who is the better driver?|*
Who controls the remote?|*
Who loses their keys more often?|*
Who falls asleep during the film?|*
Who snores?|*
Who is more stubborn?|*
Who spends more on things nobody needs?|*
Who eats the last biscuit without asking?|*
Who is grumpier before the first coffee?|*
Who remembers birthdays?|*
Who is always cold?|*
Who gets lost, even with a map?|*
Who has more clothes?|*
Who sings louder in the shower?|*
Who would survive longer without a phone?|*
Who notices first that the bin is full?|*
Who then takes it out?|*
Who starts the silly discussions?|*
Who is usually right?|*
Who reads the instructions?|*
Who talks to animals in a funny voice?|*
Who is better with money?|*
Who is more romantic?|*
Who packs too much?|*
Who is late?|*
Who does the better impressions?|*
Who hates losing a game more?|*
Who steals chips off the other plate?|*
''';

const _rather = '''
Would you rather
Would you rather…|always be ten minutes late|always be an hour early
Would you rather…|talk to animals|speak every language
Would you rather…|give up cheese|give up chocolate
Would you rather…|fight one horse-sized duck|fight a hundred duck-sized horses
Would you rather…|never queue again|never sit in traffic again
Would you rather…|live by the sea|live in the mountains
Would you rather…|be able to fly|be invisible
Would you rather…|only whisper|only shout
Would you rather…|have a personal chef|have a personal driver
Would you rather…|see the future|change the past
Would you rather…|have fingers as long as legs|have legs as long as fingers
Would you rather…|always have a stone in your shoe|always have an eyelash in your eye
Would you rather…|live without music|live without films
Would you rather…|be the funniest person in the room|be the cleverest person in the room
Would you rather…|sneeze glitter|sweat maple syrup
Would you rather…|spend a week in a forest|spend a week in a shopping centre
Would you rather…|have a dragon as big as a cat|have a cat as big as a dragon
Would you rather…|eat breakfast for every meal|never eat breakfast again
Would you rather…|have a rewind button|have a pause button
Would you rather…|be famous now|be famous after you die
Would you rather…|always say what you think|never speak again
Would you rather…|sleep in a treehouse|sleep in a submarine
Would you rather…|do the dishes forever|do the laundry forever
Would you rather…|have summer all year|have winter all year
Would you rather…|be stuck in a lift with your boss|be stuck in a lift with your ex
Would you rather…|have a robot that cleans|have a robot that cooks
Would you rather…|wear a tuxedo every day|wear pyjamas every day
Would you rather…|win an Oscar|win an Olympic medal
Would you rather…|know how you die|know when you die
Would you rather…|have hiccups for a year|have an itch for a year
''';

const _favourites = '''
Favourites
Best season?|Spring|Summer|Autumn|Winter
Best meal of the day?|Breakfast|Lunch|Dinner|Midnight snack
Tea or coffee?|Tea|Coffee|Both, constantly|Neither
Best takeaway?|Pizza|Curry|Sushi|Burgers|Chinese
Best thing about a Sunday?|Sleeping in|A long walk|A big lunch|Doing nothing at all
Best kind of film?|Comedy|Thriller|Romance|Science fiction|Horror
Best pet?|Dog|Cat|Something with feathers|None, thanks
Best ice cream?|Chocolate|Vanilla|Something fruity|Pistachio|Whatever is largest
Best way to travel?|Train|Car|Plane|Bicycle|Boat
Best holiday?|Beach|City|Mountains|Staying at home
Best time of day?|Early morning|Afternoon|Evening|The middle of the night
Best smell?|Fresh bread|Coffee|Rain|Cut grass|A new book
Best superpower?|Flying|Time travel|Mind reading|Teleporting
Best music for the car?|Rock|Pop|Something from the nineties|A podcast|Silence
Best potato?|Chips|Mashed|Roast|Crisps
Best way to spend an evening?|A series|A game|Out with friends|A book|Bed at nine
Best cheese?|Something that smells|Cheddar|Mozzarella|Goat|No cheese
Best weather?|Hot sun|Thunderstorm|Snow|A cool breeze
Best breakfast?|Something sweet|Eggs|Cereal|Only coffee
Best drink on a night out?|Beer|Wine|A cocktail|Something without alcohol
Best thing to get as a present?|Something useful|Something silly|Something handmade|A trip
Best room in the house?|Kitchen|Bedroom|Living room|Bathroom
Best way to get exercise?|Walking|Swimming|Dancing|The gym|Avoiding it
Best cake?|Chocolate|Carrot|Lemon|Cheesecake
Best colour for a car?|Red|Black|White|Blue|Something loud
Best day of the week?|Friday|Saturday|Sunday|Honestly, Tuesday
Best comfort when you're ill?|Soup|A film|Being left alone|Being pampered
Best thing on toast?|Butter|Jam|Cheese|Avocado|Marmite
Best excuse to leave a party?|Early start tomorrow|A headache|The cat|Just vanishing
Best emoji?|😂|❤️|🙃|👍|💩
''';

const _likely = '''
Most likely to
…get lost on the way home?|*
…cry at an advert?|*
…adopt a third cat?|*
…win a quiz show?|*
…laugh at the worst moment?|*
…become famous by accident?|*
…survive a zombie apocalypse?|*
…be the first one eaten by the zombies?|*
…buy something at three in the morning?|*
…start dancing in a supermarket?|*
…forget an anniversary?|*
…argue with a stranger on the internet?|*
…talk their way out of a fine?|*
…break something and say nothing?|*
…send a message to the wrong person?|*
…eat something that fell on the floor?|*
…become a millionaire?|*
…lose the millions within a year?|*
…join a circus?|*
…befriend everybody at a party?|*
…hide from a visitor behind the sofa?|*
…give a speech without being asked?|*
…burn a salad?|*
…read the end of the book first?|*
…spoil a surprise?|*
…climb a tree at eighty?|*
…believe a ridiculous rumour?|*
…turn back to check the front door?|*
…name a plant?|*
…run a marathon?|*
…run a marathon because of a bet?|*
''';

const _dreams = '''
Dreams and what ifs
You win the lottery. The first thing you do?|Tell everybody|Tell nobody|Quit the job|Book a trip|Buy a house
Where would you like to live one day?|Here|By the sea|In a big city|In the middle of nowhere
A free year. What do you do with it?|Travel|Learn something|Build something|Rest
You can go back in time. Where to?|Ancient Rome|The Middle Ages|The sixties|My own childhood
A ticket to space, one way back included?|Yes, today|Only if you come too|No chance
You wake up as an animal. Which one?|Cat|Eagle|Dolphin|Sloth
You open a little business. What is it?|A café|A bookshop|A workshop|A guest house|Something online
Dinner with anybody. Who?|Someone famous|Someone from history|Someone in the family who is gone|Just you
One skill, learned overnight?|An instrument|A language|Cooking like a chef|A sport
The house is on fire, everybody is safe. What do you save?|Photos|The computer|Something from childhood|Clothes, obviously
You are a ghost. What do you do?|Haunt somebody|Watch films all day|Travel for free|Move small things around
One problem in the world solved?|Climate|Hunger|War|Illness
You may break one law, once. Which?|Speed limit|A heist, a stylish one|Trespassing somewhere beautiful|None, I'd be too nervous
You get a time capsule. What goes in?|A letter|Photos|My phone|A recipe
An island, one thing with you?|A knife|A book|A radio|You
You write a book. What about?|My life|A crime|A love story|Dragons|How to do something
When you're old, you are…|Travelling|In the garden|Spoiling grandchildren|Still working|Causing trouble
The perfect job?|Outside|With people|With my hands|Alone with a computer|None
You meet yourself at fifteen. What do you say?|It'll be fine|Study more|Study less|Don't get that haircut
A film of your life. What is it?|Comedy|Drama|Adventure|A long documentary
You can stay one age for ever. Which?|Ten|Twenty|Thirty-five|Whatever I am now
An unexpected day off?|Bed|Outside|Tidy up|See friends
A magic door in the house leads to…|A beach|A library|A mountain hut|My favourite restaurant
You have to move abroad. Where?|Italy|Japan|New Zealand|Canada|Somewhere nobody expects
You get a statue. What are you doing?|Pointing at something|Riding a horse|Drinking coffee|Laughing
The robots take over. You…|Resist|Join them|Unplug one|Ask them to do the dishes
You can know one thing for certain. What?|If there are aliens|What happens after death|Who really likes me|Next week's lottery numbers
You host a radio show. When?|In the morning|At lunch|Late at night
You find a wallet full of money…|Take it to the police|Find the owner myself|Leave it there|Be tempted for a minute
Would you like to live for ever?|Yes|No|Only with company
''';

const _date = '''
Date night
The perfect first date?|Dinner|A walk|Something with adrenaline|Drinks that get out of hand
What did you notice first?|The eyes|The smile|The voice|The humour|The bum
Who made the first move?|*
Who was more nervous on the first date?|*
Who is the better kisser?|*
Who flirts better?|*
Who falls asleep first?|*
Who says "I love you" more often?|*
Best compliment?|You're funny|You're beautiful|You're clever|You smell nice
The way to your heart?|Food|Jokes|Little notes|A massage|Doing the dishes
Best kind of cuddle?|Big spoon|Little spoon|Head on the shoulder|Two minutes, then space
Holding hands in public?|Always|Sometimes|Only when it's cold
Candlelight or…|Candlelight|Fairy lights|Lights off|Whatever, I'm hungry
Best kiss?|In the rain|In the kitchen|At the airport|The very first one
A weekend away. Where?|A cabin with a fire|A fancy hotel|A tent|A city with good food
What would you wear to impress me?|Something elegant|Something black|My favourite jumper|Very little
Breakfast in bed?|Yes please|Only without crumbs|I'd rather make it for you|Bed is for sleeping
Who starts the pillow fight?|*
What makes you weak at the knees?|A look|A voice|A scent|A good kiss on the neck
Best song to dance to in the kitchen?|A slow one|Something from our past|Something ridiculous|I don't dance. Watch me
A love letter?|I'd write one tonight|I'd love to get one|A message will do|With drawings
Who is jealous sooner?|*
Best surprise?|Flowers|A trip|A meal|An evening without phones
Who has the better chat-up lines?|*
Pyjamas?|Matching ones|An old T-shirt|What pyjamas?
Our film would be…|A comedy|A romance|An action film|Not for children
After an argument…|A hug|A joke|A bit of quiet|Cake
Who is the bigger romantic?|*
Tonight?|Sofa and a film|Out for dinner|An early night|An early night, wink wink
Which of us would win at strip poker?|*
''';
