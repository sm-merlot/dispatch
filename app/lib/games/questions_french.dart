import '../words/tr.dart';
import 'questions.dart';

/// A question of a set that comes with the app, an answer or a set's name in
/// the user's language. Messages have them in English, so each of the two reads
/// their own. What people wrote themselves stays as it is.
String trQuestion(String text) => language == Language.french ? _french[text] ?? text : text;

/// Line by line as [questionTexts], and each answer in its place.
final Map<String, String> _french = {
  for (final (i, set) in questionTexts.indexed)
    for (final (english, french) in _pairs(set.trim().split('\n'), _sets[i].trim().split('\n')))
      for (final (n, part) in english.split('|').indexed)
        if (part != '*') part: spaced(french.split('|')[n]),
};

Iterable<(String, String)> _pairs(List<String> a, List<String> b) => [for (var i = 0; i < a.length; i++) (a[i], b[i])];

const _sets = [_us, _rather, _favourites, _likely, _dreams, _date];

const _us = '''
Notre quotidien
Qui prend toute la couette ?|*
Qui s’excuse en premier ?|*
Qui met le plus de temps à se préparer ?|*
Qui cuisine le mieux ?|*
Qui conduit le mieux ?|*
Qui garde la télécommande ?|*
Qui perd le plus souvent ses clés ?|*
Qui s’endort pendant le film ?|*
Qui ronfle ?|*
Qui est la plus grosse tête de mule ?|*
Qui dépense le plus pour des choses inutiles ?|*
Qui mange le dernier biscuit sans demander ?|*
Qui est le plus grognon avant le premier café ?|*
Qui pense aux anniversaires ?|*
Qui a toujours froid ?|*
Qui se perd, même avec une carte ?|*
Qui a le plus de vêtements ?|*
Qui chante le plus fort sous la douche ?|*
Qui survivrait le plus longtemps sans téléphone ?|*
Qui remarque en premier que la poubelle est pleine ?|*
Et qui la sort ?|*
Qui lance les discussions absurdes ?|*
Qui a raison, en général ?|*
Qui lit le mode d’emploi ?|*
Qui parle aux animaux avec une drôle de voix ?|*
Qui gère le mieux l’argent ?|*
Qui est le plus romantique ?|*
Qui emporte trop d’affaires en voyage ?|*
Qui est en retard ?|*
Qui fait les meilleures imitations ?|*
Qui déteste le plus perdre à un jeu ?|*
Qui pique des frites dans l’autre assiette ?|*
''';

const _rather = '''
Tu préfères
Tu préfères…|toujours avoir dix minutes de retard|toujours avoir une heure d’avance
Tu préfères…|parler aux animaux|parler toutes les langues
Tu préfères…|renoncer au fromage|renoncer au chocolat
Tu préfères…|affronter un canard grand comme un cheval|affronter cent chevaux grands comme des canards
Tu préfères…|ne plus jamais faire la queue|ne plus jamais être dans les bouchons
Tu préfères…|vivre à la mer|vivre à la montagne
Tu préfères…|savoir voler|être invisible
Tu préfères…|ne plus que chuchoter|ne plus que crier
Tu préfères…|avoir un chef à la maison|avoir un chauffeur
Tu préfères…|voir l’avenir|changer le passé
Tu préfères…|avoir des doigts longs comme des jambes|avoir des jambes longues comme des doigts
Tu préfères…|toujours avoir un caillou dans la chaussure|toujours avoir un cil dans l’œil
Tu préfères…|vivre sans musique|vivre sans films
Tu préfères…|être la personne la plus drôle de la pièce|être la personne la plus maligne de la pièce
Tu préfères…|éternuer des paillettes|transpirer du sirop d’érable
Tu préfères…|passer une semaine en forêt|passer une semaine dans un centre commercial
Tu préfères…|avoir un dragon de la taille d’un chat|avoir un chat de la taille d’un dragon
Tu préfères…|manger un petit-déjeuner à chaque repas|ne plus jamais prendre de petit-déjeuner
Tu préfères…|avoir un bouton retour en arrière|avoir un bouton pause
Tu préfères…|être célèbre maintenant|être célèbre après ta mort
Tu préfères…|toujours dire ce que tu penses|ne plus jamais parler
Tu préfères…|dormir dans une cabane dans les arbres|dormir dans un sous-marin
Tu préfères…|faire la vaisselle pour toujours|faire la lessive pour toujours
Tu préfères…|avoir l’été toute l’année|avoir l’hiver toute l’année
Tu préfères…|rester coincé dans l’ascenseur avec ton chef|rester coincé dans l’ascenseur avec ton ex
Tu préfères…|avoir un robot qui fait le ménage|avoir un robot qui fait la cuisine
Tu préfères…|porter un smoking tous les jours|porter un pyjama tous les jours
Tu préfères…|gagner un Oscar|gagner une médaille olympique
Tu préfères…|savoir comment tu vas mourir|savoir quand tu vas mourir
Tu préfères…|avoir le hoquet pendant un an|avoir des démangeaisons pendant un an
''';

const _favourites = '''
Préférences
La meilleure saison ?|Le printemps|L’été|L’automne|L’hiver
Le meilleur repas de la journée ?|Petit-déjeuner|Déjeuner|Dîner|Casse-croûte de minuit
Thé ou café ?|Thé|Café|Les deux, sans arrêt|Ni l’un ni l’autre
Le meilleur plat à emporter ?|Pizza|Curry|Sushis|Burgers|Chinois
Le mieux, dans un dimanche ?|La grasse matinée|Une longue balade|Un grand déjeuner|Ne rien faire du tout
Le meilleur genre de film ?|Comédie|Thriller|Romance|Science-fiction|Horreur
Le meilleur animal de compagnie ?|Chien|Chat|Quelque chose avec des plumes|Aucun, merci
La meilleure glace ?|Chocolat|Vanille|Aux fruits|Pistache|La plus grosse
La meilleure façon de voyager ?|Train|Voiture|Avion|Vélo|Bateau
Les meilleures vacances ?|Plage|Ville|Montagne|Rester à la maison
Le meilleur moment de la journée ?|Tôt le matin|L’après-midi|Le soir|Le milieu de la nuit
La meilleure odeur ?|Pain frais|Café|Pluie|Herbe coupée|Livre neuf
Le meilleur superpouvoir ?|Voler|Voyager dans le temps|Lire dans les pensées|Se téléporter
La meilleure musique en voiture ?|Rock|Pop|Un truc des années 90|Un podcast|Le silence
La meilleure pomme de terre ?|Frites|Purée|Au four|Chips
La meilleure façon de passer une soirée ?|Une série|Un jeu|Sortir avec des amis|Un livre|Au lit à neuf heures
Le meilleur fromage ?|Un qui sent fort|Cheddar|Mozzarella|Chèvre|Pas de fromage
La meilleure météo ?|Grand soleil|Orage|Neige|Une brise fraîche
Le meilleur petit-déjeuner ?|Quelque chose de sucré|Des œufs|Des céréales|Juste un café
La meilleure boisson en soirée ?|Bière|Vin|Un cocktail|Quelque chose sans alcool
Le meilleur cadeau à recevoir ?|Quelque chose d’utile|Quelque chose de rigolo|Quelque chose fait main|Un voyage
La meilleure pièce de la maison ?|La cuisine|La chambre|Le salon|La salle de bains
La meilleure façon de bouger ?|Marcher|Nager|Danser|La salle de sport|L’éviter
Le meilleur gâteau ?|Chocolat|Carotte|Citron|Cheesecake
La meilleure couleur de voiture ?|Rouge|Noir|Blanc|Bleu|Quelque chose de voyant
Le meilleur jour de la semaine ?|Vendredi|Samedi|Dimanche|Franchement, mardi
Le meilleur réconfort quand on est malade ?|Une soupe|Un film|Qu’on me laisse tranquille|Qu’on me chouchoute
Le mieux, sur une tartine ?|Beurre|Confiture|Fromage|Avocat|Marmite
La meilleure excuse pour quitter une fête ?|Je me lève tôt demain|Un mal de tête|Le chat|Disparaître sans rien dire
Le meilleur emoji ?|😂|❤️|🙃|👍|💩
''';

const _likely = '''
Qui est capable de
…se perdre en rentrant à la maison ?|*
…pleurer devant une pub ?|*
…adopter un troisième chat ?|*
…gagner un jeu télévisé ?|*
…rire au pire moment ?|*
…devenir célèbre par accident ?|*
…survivre à une apocalypse zombie ?|*
…se faire manger en premier par les zombies ?|*
…acheter quelque chose à trois heures du matin ?|*
…se mettre à danser dans un supermarché ?|*
…oublier un anniversaire de couple ?|*
…se disputer avec un inconnu sur internet ?|*
…échapper à une amende en parlant bien ?|*
…casser quelque chose et ne rien dire ?|*
…envoyer un message à la mauvaise personne ?|*
…manger quelque chose tombé par terre ?|*
…devenir millionnaire ?|*
…perdre les millions en un an ?|*
…s’engager dans un cirque ?|*
…devenir ami avec tout le monde à une fête ?|*
…se cacher d’un visiteur derrière le canapé ?|*
…faire un discours sans qu’on le demande ?|*
…rater une salade ?|*
…lire d’abord la fin du livre ?|*
…gâcher une surprise ?|*
…grimper à un arbre à quatre-vingts ans ?|*
…croire une rumeur ridicule ?|*
…faire demi-tour pour vérifier la porte ?|*
…donner un nom à une plante ?|*
…courir un marathon ?|*
…courir un marathon à cause d’un pari ?|*
''';

const _dreams = '''
Rêves et suppositions
Tu gagnes au loto. La première chose que tu fais ?|Le dire à tout le monde|Ne le dire à personne|Démissionner|Réserver un voyage|Acheter une maison
Où aimerais-tu vivre un jour ?|Ici|Au bord de la mer|Dans une grande ville|Au milieu de nulle part
Une année libre. Tu en fais quoi ?|Voyager|Apprendre quelque chose|Construire quelque chose|Me reposer
Tu peux remonter le temps. Tu vas où ?|La Rome antique|Le Moyen Âge|Les années soixante|Ma propre enfance
Un billet pour l’espace, retour compris ?|Oui, aujourd’hui|Seulement si tu viens aussi|Jamais de la vie
Tu te réveilles en animal. Lequel ?|Chat|Aigle|Dauphin|Paresseux
Tu ouvres un petit commerce. C’est quoi ?|Un café|Une librairie|Un atelier|Une maison d’hôtes|Quelque chose en ligne
Un dîner avec n’importe qui. Qui ?|Quelqu’un de célèbre|Quelqu’un de l’histoire|Quelqu’un de la famille qui n’est plus là|Juste toi
Un talent, appris en une nuit ?|Un instrument|Une langue|Cuisiner comme un chef|Un sport
La maison brûle, tout le monde est à l’abri. Tu sauves quoi ?|Des photos|L’ordinateur|Un souvenir d’enfance|Les vêtements, évidemment
Tu es un fantôme. Tu fais quoi ?|Hanter quelqu’un|Regarder des films toute la journée|Voyager gratuitement|Déplacer des petits objets
Un problème du monde résolu ?|Le climat|La faim|La guerre|La maladie
Tu peux enfreindre une loi, une fois. Laquelle ?|La limite de vitesse|Un casse, mais élégant|Entrer en douce dans un bel endroit|Aucune, j’aurais trop peur
Une capsule temporelle. Tu y mets quoi ?|Une lettre|Des photos|Mon téléphone|Une recette
Une île, une seule chose avec toi ?|Un couteau|Un livre|Une radio|Toi
Tu écris un livre. Il parle de quoi ?|Ma vie|Un crime|Une histoire d’amour|Des dragons|Comment faire quelque chose
Quand tu seras vieux, tu seras…|En voyage|Au jardin|À gâter les petits-enfants|Encore au travail|À semer la pagaille
Le métier parfait ?|Dehors|Avec des gens|Avec mes mains|Seul avec un ordinateur|Aucun
Tu te rencontres à quinze ans. Tu te dis quoi ?|Ça va aller|Travaille plus|Travaille moins|Évite cette coupe de cheveux
Un film de ta vie. C’est quoi ?|Comédie|Drame|Aventure|Long documentaire
Tu peux garder un âge pour toujours. Lequel ?|Dix ans|Vingt ans|Trente-cinq ans|Le mien, maintenant
Un jour de congé inattendu ?|Le lit|Dehors|Du rangement|Voir des amis
Une porte magique dans la maison mène à…|Une plage|Une bibliothèque|Un refuge de montagne|Mon restaurant préféré
Tu dois partir vivre à l’étranger. Où ?|En Italie|Au Japon|En Nouvelle-Zélande|Au Canada|Là où personne ne s’y attend
On te fait une statue. Tu y fais quoi ?|Je montre quelque chose du doigt|Je monte à cheval|Je bois un café|Je ris
Les robots prennent le pouvoir. Toi, tu…|Résistes|Les rejoins|En débranches un|Leur demandes de faire la vaisselle
Tu peux savoir une chose avec certitude. Quoi ?|Si les extraterrestres existent|Ce qu’il y a après la mort|Qui m’aime vraiment|Les numéros du loto de la semaine prochaine
Tu animes une émission de radio. Quand ?|Le matin|À midi|Tard le soir
Tu trouves un portefeuille plein d’argent…|Je l’apporte à la police|Je cherche moi-même à qui il est|Je le laisse là|J’hésite une minute
Tu aimerais vivre pour toujours ?|Oui|Non|Seulement en bonne compagnie
''';

const _date = '''
Soirée en amoureux
Le premier rendez-vous parfait ?|Dîner|Balade|Quelque chose avec de l’adrénaline|Quelques verres qui dérapent
Tu as remarqué quoi en premier ?|Les yeux|Le sourire|La voix|L’humour|Les fesses
Qui a fait le premier pas ?|*
Qui avait le plus le trac au premier rendez-vous ?|*
Qui embrasse le mieux ?|*
Qui drague le mieux ?|*
Qui s’endort en premier ?|*
Qui dit le plus souvent « je t’aime » ?|*
Le meilleur compliment ?|Tu es drôle|Tu es magnifique|Tu es brillant|Tu sens bon
Le chemin vers ton cœur ?|La nourriture|Les blagues|Les petits mots|Un massage|Faire la vaisselle
Le meilleur câlin ?|Grande cuillère|Petite cuillère|La tête sur l’épaule|Deux minutes, puis de l’air
Se tenir la main en public ?|Toujours|Parfois|Seulement quand il fait froid
Bougies ou…|Bougies|Guirlandes lumineuses|Lumière éteinte|Peu importe, j’ai faim
Le meilleur baiser ?|Sous la pluie|Dans la cuisine|À l’aéroport|Le tout premier
Un week-end ailleurs. Où ?|Un chalet avec une cheminée|Un hôtel chic|Une tente|Une ville où on mange bien
Tu porterais quoi pour m’impressionner ?|Quelque chose d’élégant|Quelque chose de noir|Mon pull préféré|Pas grand-chose
Petit-déjeuner au lit ?|Oh oui|Seulement sans miettes|Je préfère te le préparer|Le lit, c’est pour dormir
Qui lance la bataille d’oreillers ?|*
Qu’est-ce qui te fait craquer ?|Un regard|Une voix|Un parfum|Un baiser dans le cou
La meilleure chanson pour danser dans la cuisine ?|Un slow|Une chanson de notre histoire|Quelque chose de ridicule|Je ne danse pas. Regarde bien
Une lettre d’amour ?|J’en écrirais une ce soir|J’adorerais en recevoir une|Un message suffira|Avec des dessins
Qui est jaloux le plus vite ?|*
La meilleure surprise ?|Des fleurs|Un voyage|Un repas|Une soirée sans téléphones
Qui a les meilleures phrases de drague ?|*
En pyjama ?|Assortis|Un vieux T-shirt|Quel pyjama ?
Notre film serait…|Une comédie|Une romance|Un film d’action|Interdit aux enfants
Après une dispute…|Un câlin|Une blague|Un peu de calme|Du gâteau
Qui est le plus romantique des deux ?|*
Ce soir ?|Canapé et film|Dîner dehors|Au lit de bonne heure|Au lit de bonne heure, clin d’œil
Qui de nous deux gagnerait au strip-poker ?|*
''';
