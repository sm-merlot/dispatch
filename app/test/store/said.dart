import 'package:client/words/tr.dart';

/// Who says what. Without anybody it is the user.
typedef Line = ({String? from, String text});

/// All that is to read in the pictures for the stores and isn't the app's own:
/// a title and what is below it for each, and what the made-up friends write.
class Said {
  const Said({required this.together, required this.safe, required this.play, required this.football, required this.yours, required this.crew, required this.mia, required this.jonas, required this.lea, required this.tom, required this.nina, required this.paul, required this.emma, required this.group});
  final (String, String) together, safe, play, football, yours;
  final String crew;
  final List<Line> mia, jonas, lea, tom, nina, paul, emma, group;
}

/// A new language of the app needs its own here.
const said = {
  Language.english: Said(
    together: ('Your people, one place', 'Chats, groups, calls and games'),
    safe: ('Only you two can read it', 'End-to-end encrypted, with stickers'),
    play: ('Games for your friends', 'Fight, play football, burn the soup'),
    football: ('Studs up!', 'Football with a slice of pizza in the team'),
    yours: ('Every chat its own look', 'And a game in the middle of it'),
    crew: 'Friday crew',
    mia: [
      (from: 'Mia', text: 'Are we still on for Friday?'),
      (from: null, text: 'Of course! I booked a table for five'),
      (from: 'Mia', text: ':sticker:'),
      (from: 'Mia', text: 'They have live music from nine 🎶'),
      (from: null, text: 'Then I need my dancing shoes 💃'),
      (from: 'Mia', text: 'Loser of tonight\'s match buys the first round'),
    ],
    jonas: [(from: 'Jonas', text: 'Your kitchen is on fire. In the game, I mean')],
    lea: [(from: 'Lea', text: 'The photos from the lake are so good!')],
    nina: [(from: 'Nina', text: 'One more round? 🥊')],
    paul: [(from: 'Paul', text: 'I moved the plants inside, all fine 🪴')],
    emma: [(from: null, text: 'Call you after work'), (from: 'Emma', text: 'Perfect 🎧')],
    tom: [(from: null, text: 'Good luck tomorrow! 🍀'), (from: 'Tom', text: 'Thank you, I\'ll need it')],
    group: [
      (from: 'Jonas', text: 'Who brings the speakers?'),
      (from: 'Lea', text: 'Me! And I win this one 😎'),
      (from: 'Tom', text: 'I bet a pizza on Lea 🍕'),
    ],
  ),
  Language.french: Said(
    together: ('Tes amis, au même endroit', 'Discussions, groupes, appels et jeux'),
    safe: ('Vous seuls pouvez le lire', 'Chiffré de bout en bout, avec des stickers'),
    play: ('Des jeux entre amis', 'Bagarre, foot et soupe brûlée'),
    football: ('Crampons dehors\u00A0!', 'Du foot avec une part de pizza dans l’équipe'),
    yours: ('Chaque discussion a son style', 'Et un jeu en plein milieu'),
    crew: 'La bande du vendredi',
    mia: [
      (from: 'Mia', text: 'C’est toujours bon pour vendredi\u00A0?'),
      (from: null, text: 'Bien sûr\u00A0! J’ai réservé pour cinq'),
      (from: 'Mia', text: ':sticker:'),
      (from: 'Mia', text: 'Il y a un concert à partir de neuf heures 🎶'),
      (from: null, text: 'Alors je sors mes chaussures de danse 💃'),
      (from: 'Mia', text: 'Qui perd le match ce soir paie la première tournée'),
    ],
    jonas: [(from: 'Jonas', text: 'Ta cuisine brûle. Dans le jeu, je veux dire')],
    lea: [(from: 'Lea', text: 'Les photos du lac sont trop belles\u00A0!')],
    nina: [(from: 'Nina', text: 'Encore une manche\u00A0? 🥊')],
    paul: [(from: 'Paul', text: 'J’ai rentré les plantes, tout va bien 🪴')],
    emma: [(from: null, text: 'Je t’appelle après le travail'), (from: 'Emma', text: 'Parfait 🎧')],
    tom: [(from: null, text: 'Bonne chance pour demain\u00A0! 🍀'), (from: 'Tom', text: 'Merci, j’en aurai besoin')],
    group: [
      (from: 'Jonas', text: 'Qui apporte les enceintes\u00A0?'),
      (from: 'Lea', text: 'Moi\u00A0! Et je gagne celle-ci 😎'),
      (from: 'Tom', text: 'Je parie une pizza sur Lea 🍕'),
    ],
  ),
  Language.german: Said(
    together: ('Deine Leute an einem Ort', 'Chats, Gruppen, Anrufe und Spiele'),
    safe: ('Nur ihr zwei könnt es lesen', 'Ende-zu-Ende-verschlüsselt, mit Stickern'),
    play: ('Spiele für deine Freunde', 'Prügeln, kicken, Suppe anbrennen lassen'),
    football: ('Blutgrätsche!', 'Fußball mit einem Stück Pizza im Team'),
    yours: ('Jeder Chat mit eigenem Look', 'Und mittendrin ein Spiel'),
    crew: 'Freitagsrunde',
    mia: [
      (from: 'Mia', text: 'Bleibt es bei Freitag?'),
      (from: null, text: 'Klar! Ich habe einen Tisch für fünf reserviert'),
      (from: 'Mia', text: ':sticker:'),
      (from: 'Mia', text: 'Ab neun gibt es Livemusik 🎶'),
      (from: null, text: 'Dann brauche ich meine Tanzschuhe 💃'),
      (from: 'Mia', text: 'Wer heute Abend verliert, zahlt die erste Runde'),
    ],
    jonas: [(from: 'Jonas', text: 'Deine Küche brennt. Im Spiel, meine ich')],
    lea: [(from: 'Lea', text: 'Die Fotos vom See sind so schön!')],
    nina: [(from: 'Nina', text: 'Noch eine Runde? 🥊')],
    paul: [(from: 'Paul', text: 'Die Pflanzen sind drinnen, alles gut 🪴')],
    emma: [(from: null, text: 'Ich rufe dich nach der Arbeit an'), (from: 'Emma', text: 'Perfekt 🎧')],
    tom: [(from: null, text: 'Viel Glück morgen! 🍀'), (from: 'Tom', text: 'Danke, das kann ich brauchen')],
    group: [
      (from: 'Jonas', text: 'Wer bringt die Boxen mit?'),
      (from: 'Lea', text: 'Ich! Und das hier gewinne ich 😎'),
      (from: 'Tom', text: 'Ich wette eine Pizza auf Lea 🍕'),
    ],
  ),
};
