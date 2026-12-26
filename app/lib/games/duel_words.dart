import 'word_by_word.dart';

/// Words everybody knows, to be guessed: those in the word list are often rare.
List<String> duelWords(Letters letters) => _split[letters]!;

final _split = {
  Letters.english: _english.trim().toUpperCase().split(RegExp(r'\s+')),
  Letters.french: _french.trim().toUpperCase().split(RegExp(r'\s+')),
};

const _english = '''
about above actor acute admit adopt adult after again agent agree ahead alarm album alert alien alike alive allow alone along
alter amber among angel anger angle angry ankle apart apple apply apron arena argue arise armor aroma arrow aside asset atlas
attic audio avoid awake award aware awful bacon badge bagel baker basic basil basin batch beach beard beast begin being belly
below bench berry birth black blade blame blank blast blaze blend bless blind blink block blond bloom blown blues blunt blush
board boast bonus boost booth bored bound bowel brain brake brand brave bread break breed brick bride brief bring broad broke
broom brown brush build bunch burst buyer cabin cable camel candy canoe cargo carol carry carve catch cause cedar chain chair
chalk charm chart chase cheap cheat check cheek cheer chess chest chief child chili chill choir chord chore chunk cider civic
civil claim clash class clean clear clerk click cliff climb cling cloak clock close cloth cloud clown coach coast cocoa comet
comic coral couch cough could count court cover crack craft crane crash crawl crazy cream creek creep crest crime crisp cross
crowd crown crude cruel crumb crush crust curly curry curve cycle daily dairy daisy dance death debut decay delay dense depth
diary digit diner dirty ditch diver dizzy dodge donor doubt dough dozen draft drain drama dream dress drift drill drink drive
drown eager eagle early earth easel eight elbow elder elect empty enemy enjoy enter entry equal error essay event every exact
exist extra fable faint fairy faith false fancy fault feast fence ferry fever fiber field fifth fifty fight final first flame
flash fleet flesh float flock flood floor flour fluid flute focus force forge forty found frame fresh front frost fruit funny
gecko genre ghost giant given glass gleam globe gloom glory glove going grace grade grain grand grant grape graph grasp grass
grave gravy great greed green greet grief grill grind groan groom group grown guard guess guest guide habit happy harsh haste
haunt heart heavy hedge hello hinge hobby honey honor horse hotel hound house human humor hurry ideal image imply index inner
input irony ivory jeans jelly jewel joint joker judge juice juicy jumbo karma kayak ketch kiosk knife knock known label labor
large laser latch later laugh layer learn least leave lemon level lever light lilac limit linen liver llama local lodge logic
loose lorry lover lower loyal lucky lunar lunch magic major maker mango maple march marry match maybe mayor medal melon mercy
merge merit merry metal meter midst might minor minus model money month moose moral motor mount mouse mouth movie muddy mural
music naive nasty naval nerve never newly night noble noise north novel nurse ocean offer often olive onion opera orbit order
other otter outer owner oxide paint panda panel panic paper party pasta paste patch pause peace peach pearl pedal penny perch
petal phase phone photo piano piece pilot pinch pizza place plain plane plant plate plaza plead point polar porch pouch pound
power press price pride prime print prize proof proud prove pulse punch pupil puppy purse queen query quest queue quick quiet
quilt quite quota quote radar radio raise rally ranch range rapid ratio raven reach react ready realm rebel refer relax reply
rider ridge right rigid rinse risky rival river roast robin robot rocky rogue roman rough round route royal rugby ruler rural
salad salon salty sandy sauce scale scare scarf scene scent scoop scope score scout screw seven shade shake shall shame shape
share shark sharp sheep sheet shelf shell shift shine shiny shirt shock shoes shoot shore short shout shown sight silly since
siren skate skill skirt skull slate sleep slice slide slope small smart smell smile smoke snack snail snake sneak solar solid
solve sorry sound south space spare spark speak spear speed spell spend spice spicy spill spine split spoil spoon sport spray
squad stack staff stage stain stair stake stamp stand stare start state steak steal steam steel steep stern stick stiff still
sting stock stone stool store storm story stove straw strip stuck study stuff style sugar suite sunny super surge swamp swarm
sweat sweep sweet swell swift swing sword syrup table taste teach teeth tempo tenth thank theme there thick thief thing think
third thorn those three throw thumb tiger tight timer tired title toast today token tooth topic torch total touch tough towel
tower toxic trace track trade trail train trait trash treat trend trial tribe trick troop trout truck truly trunk trust
truth tulip tuned twice twist ultra uncle under union unite unity until upper upset urban usage usual vague valid value valve
vapor vault video villa viral virus visit vital vivid vocal voice wagon waist waste watch water weary weave wedge weigh weird
whale wheat wheel where which while whirl white whole whose widow width windy witch woman world worry worth would wound wrist
write wrong yacht yeast yield young youth zebra
''';

const _french = '''
abord abris achat acide acier actif adieu adore aider aigle aigre aimer ainsi ajout album algue alibi aller aloes amant ambre
amour ample ancre anime annee antre appel apres arbre arche arene arete armee arome arret assez astre atlas atome atout aucun
audio avant avare avion avise avoir avril bague bains balai balle banal bande barbe barre baton beaux belle berge beton biche
bidon bijou bilan biner bison blanc bleue blond bocal boeuf boire boite bombe bonne bonus borne botte boule bourg bravo breve
brise bruit brume brune brute buche bulle buste cable cacao cache cadre calin calme canal canoe carre carte casse
cause ceder celui cerne chair champ chant chaos chars chaud chene chere chien chiot choix chose chute cible cidre citer civil
clair clous cobra coeur colis colle comme conte copie coque corde corne corps cotes coude coupe cours court crabe craie crane
creer creme crepe creux crier crime crise croix cruel crues cuire culte cycle cygne danse datte debat debut decor degre delai
demie dense depot desir deuil devis digue diner divan doigt donne dosee doser douce doute douze drame droit duree duvet
eclat ecole ecran ecrin ecrou effet egale eleve email encre enfin engin ennui entre envie epais epave epice epine epoux essai
etage etain etang etape etude evier exact exile extra fable faire farce fatal faune faute femme ferme ferry fetes fibre fiere
figue filet fille films final flair fleur flore flute foire folie force foret forge forme forte foule foyer frais franc frein
frere frite froid front fruit fumee furet fusee futur gants garde gazon geant geler gemme genou genre geste gilet givre glace
gland globe gomme gorge grain grand grave grele grise grive guide habit hache haine herbe heros hetre heure hibou hiver homme
honte hotel huile humer humus idole image index jambe jante jaune jeans jeter jeune joker jolie jouer jouet jours joute
juger jupon juste kayak koala laine lampe lance lapin large larme laver lecon leger lente levre libre liens ligne lilas linge
litre livre local loupe lourd loyer lueur lundi lutin lutte luxes lycee magie maire malin mange marin marre masse match matin
mauve melon mener menus merci merle metal metre metro micro midis mieux mille mince moine moins monde monte moral morue motif
moule moyen muret musee nager nappe natte neige nerfs neveu niche noces noeud noire notre nuage nuits nuque objet ocean
odeur ombre oncle ongle opera orage ordre orgue ortie osier otage outil ouvre ovale pages paire palme panda panne paque parmi
passe patte pause pavot peche peine peler pelle pente perle perte petit phare phase photo piano piece pieds piege pince
pizza place plage plaie plane plein pleur plier plomb pluie plume poche poele poeme poete poids poing point poire pomme pompe
porte poser poste pouce poule poupe prime prise prive proie prune puits pulls purge quand quart quete queue radar radio rager
rampe rayon recif recit refus regle reine rente repas repos reste rever revue riche rires rival river robes robot roche ronde
roses rouge route royal ruban ruche ruine rural russe sable sabre sacre sages sahel salle salon salut sauce saule sauna saute
savon scene score seche seize selle semer serie serre seuil siege signe singe sirop sobre soeur solde somme sonde songe sorte
souci soude soupe sourd sport stade stage store style sucre suite sujet super tache talon tango taper tapis tarte tasse
taupe taxis teint temps tenir tente terre tetes texte theme tiede tiers tigre tirer tissu titre toile tombe tonne torse total
tours toute trace train trait trame treve tribu trois tronc trone trous truie tuile tuyau usage usine utile vache vague
valet valse varie vaste veine velos venir vente venue verre verse verte vertu veste vider vieux vigne ville virus vison vitre
vivra vivre vocal voeux voici voile voire voler volet voter votre voute voyou vraie zebre zeste
''';
