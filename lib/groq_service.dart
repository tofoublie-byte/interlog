import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class GroqService {
  static const FlutterSecureStorage _storage =
      FlutterSecureStorage();

  // Délais maximum d'attente des appels Groq
  static const Duration _delaiTranscription =
      Duration(seconds: 60);
  static const Duration _delaiOrganisation =
      Duration(seconds: 30);

  // Vocabulaire donné à Whisper pour mieux reconnaître
  // les mots techniques. À compléter avec tes propres termes
  // (noms d'équipements, de marques, de sites...).
  // Garder une phrase naturelle et courte (224 tokens max).
  static const String vocabulaireTranscription =
      'Rapport d’intervention de maintenance. '
      'Début, fin, machine, description, lieu. '
      'Horaires : 7h30, 11h00. '
      'Pompe, circulateur, chaudière fioul, pompe à chaleur PAC, '
      'plancher chauffant, ballon d’eau chaude, roulement, carter, '
      'vanne, disjoncteur, contacteur, variateur, automate, '
      'thermostat, sonde de température.';

  // Enregistrer la clé API
  Future<void> enregistrerCle(String cle) async {
    await _storage.write(
      key: 'groq_api_key',
      value: cle.trim(),
    );
  }

  // Récupérer la clé API
  Future<String?> lireCle() async {
    return await _storage.read(key: 'groq_api_key');
  }

  // Convertit une heure texte ("8h30", "08:30", "8h") en "HH:MM".
  // Retourne une chaîne vide si l'heure est absente ou invalide.
  static String normaliserHeure(String? valeur) {
    if (valeur == null) return '';

    final correspondance = RegExp(
      r'^\s*(\d{1,2})\s*[:hH]\s*(\d{1,2})?\s*$',
    ).firstMatch(valeur);

    if (correspondance == null) return '';

    final heure = int.parse(correspondance.group(1)!);
    final minute = correspondance.group(2) == null
        ? 0
        : int.parse(correspondance.group(2)!);

    if (heure > 23 || minute > 59) return '';

    return '${heure.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  // Transcrire un fichier audio en français
  Future<String> transcrireAudio(String cheminAudio) async {
    final cle = await lireCle();

    if (cle == null || cle.isEmpty) {
      throw Exception('Clé API Groq absente.');
    }

    final fichier = File(cheminAudio);

    if (!await fichier.exists()) {
      throw Exception('Fichier audio introuvable.');
    }

    final requete = http.MultipartRequest(
      'POST',
      Uri.parse(
        'https://api.groq.com/openai/v1/audio/transcriptions',
      ),
    );

    requete.headers['Authorization'] = 'Bearer $cle';

    requete.fields['model'] = 'whisper-large-v3-turbo';
    requete.fields['language'] = 'fr';
    requete.fields['response_format'] = 'json';
    requete.fields['temperature'] = '0';
    requete.fields['prompt'] = vocabulaireTranscription;

    requete.files.add(
      await http.MultipartFile.fromPath(
        'file',
        cheminAudio,
      ),
    );

    try {
      final reponse =
          await requete.send().timeout(_delaiTranscription);

      final octets =
          await reponse.stream.toBytes().timeout(_delaiTranscription);

      final resultat = utf8.decode(octets, allowMalformed: true);

      if (reponse.statusCode != 200) {
        throw Exception(
          'Erreur Groq ${reponse.statusCode} : $resultat',
        );
      }

      final donnees = jsonDecode(resultat);
      final texte = (donnees['text'] ?? '').toString().trim();

      // Quand l'audio est silencieux, Whisper peut renvoyer
      // le vocabulaire donné en prompt : on l'ignore.
      final debutVocabulaire = vocabulaireTranscription
          .substring(0, 25)
          .toLowerCase();

      if (texte.toLowerCase().startsWith(debutVocabulaire)) {
        return '';
      }

      return texte;
    } on TimeoutException {
      throw Exception(
        'Groq ne répond pas (délai dépassé). '
        'Vérifie la connexion et réessaie.',
      );
    } on SocketException {
      throw Exception('Pas de connexion internet.');
    } on http.ClientException {
      throw Exception('Pas de connexion internet.');
    }
  }

  // Organiser la transcription dans les champs d'InterLog
  // Retourne : machine, description, lieu, heure_debut, heure_fin
  // (les heures sont au format HH:MM ou vides)
  Future<Map<String, String>> organiserIntervention(
    String transcription,
  ) async {
    final cle = await lireCle();

    if (cle == null || cle.isEmpty) {
      throw Exception('Clé API Groq absente.');
    }

    final http.Response reponse;

    try {
      reponse = await http
          .post(
            Uri.parse(
              'https://api.groq.com/openai/v1/chat/completions',
            ),
            headers: {
              'Authorization': 'Bearer $cle',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': 'openai/gpt-oss-20b',
              'temperature': 0.1,
              'response_format': {
                'type': 'json_object',
              },
              'messages': [
                {
                  'role': 'system',
                  'content': _promptOrganisation,
                },
                {
                  'role': 'user',
                  'content': transcription,
                },
              ],
            }),
          )
          .timeout(_delaiOrganisation);
    } on TimeoutException {
      throw Exception(
        'Groq ne répond pas (délai dépassé). '
        'Vérifie la connexion et réessaie.',
      );
    } on SocketException {
      throw Exception('Pas de connexion internet.');
    } on http.ClientException {
      throw Exception('Pas de connexion internet.');
    }

    final corps = utf8.decode(
      reponse.bodyBytes,
      allowMalformed: true,
    );

    if (reponse.statusCode != 200) {
      throw Exception(
        'Erreur organisation Groq ${reponse.statusCode} : $corps',
      );
    }

    final Map<String, dynamic> resultat;

    try {
      final donnees = jsonDecode(corps);
      final contenu =
          donnees['choices'][0]['message']['content'].toString();

      // Retire d'éventuelles balises ```json autour de la réponse
      final propre = contenu
          .replaceAll('```json', '')
          .replaceAll('```', '')
          .trim();

      final decode = jsonDecode(propre);

      if (decode is! Map<String, dynamic>) {
        throw const FormatException('Réponse inattendue');
      }

      resultat = decode;
    } catch (_) {
      throw Exception(
        'Réponse de Groq illisible. Réessaie la dictée.',
      );
    }

    final champs = _supprimerDoublons({
      'machine': resultat['machine']?.toString().trim() ?? '',
      'description':
          resultat['description']?.toString().trim() ?? '',
      'lieu': resultat['lieu']?.toString().trim() ?? '',
      'heure_debut':
          normaliserHeure(resultat['heure_debut']?.toString()),
      'heure_fin':
          normaliserHeure(resultat['heure_fin']?.toString()),
    });

    return _completerHeures(champs, transcription);
  }

  // Heures écrites avec leurs minutes dans le texte dicté
  // (ex : "7h30 11h00" donne ["07:30", "11:00"]).
  static List<String> _heuresDansTexte(String texte) {
    final trouvees = RegExp(
      r'\b(\d{1,2})\s*[:hH]\s*(\d{2})\b',
    ).allMatches(texte);

    return trouvees
        .map((m) => normaliserHeure(m.group(0)))
        .where((h) => h.isNotEmpty)
        .toList();
  }

  // Filet de sécurité : quand le technicien dit deux heures de suite
  // (« 7h30 11h00 ») et que le modèle n'en a retenu aucune,
  // la première est le début et la seconde la fin.
  static Map<String, String> _completerHeures(
    Map<String, String> champs,
    String transcription,
  ) {
    final heures = _heuresDansTexte(transcription);

    if (heures.length < 2) return champs;

    var debut = champs['heure_debut'] ?? '';
    var fin = champs['heure_fin'] ?? '';

    if (debut.isEmpty && fin.isEmpty) {
      debut = heures[0];
      fin = heures[1];
    } else if (fin.isEmpty && debut == heures[0]) {
      fin = heures[1];
    }

    return {
      ...champs,
      'heure_debut': debut,
      'heure_fin': fin,
    };
  }

  // Texte simplifié pour comparer : minuscules, sans ponctuation
  static String _normaliserTexte(String valeur) {
    return valeur
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  // Retire les répétitions entre machine, description et lieu.
  // Aucune information n'est perdue : on supprime seulement
  // ce qui est déjà présent dans un autre champ.
  static Map<String, String> _supprimerDoublons(
    Map<String, String> champs,
  ) {
    final machine = champs['machine'] ?? '';
    var description = champs['description'] ?? '';
    var lieu = champs['lieu'] ?? '';

    final machineNorm = _normaliserTexte(machine);

    if (machineNorm.isNotEmpty) {
      // Description ou lieu identiques à la machine
      if (_normaliserTexte(description) == machineNorm) {
        description = '';
      }

      if (_normaliserTexte(lieu) == machineNorm) {
        lieu = '';
      }

      // Description qui commence par la machine : on la retire
      if (description.length > machine.length &&
          description.toLowerCase().startsWith(machine.toLowerCase())) {
        final suite = description.substring(machine.length);

        final coupeUnMot = RegExp(
          r'^[\p{L}\p{N}]',
          unicode: true,
        ).hasMatch(suite);

        if (!coupeUnMot) {
          final reste = suite
              .replaceFirst(RegExp(r'^[\s.,;:\-–—]+'), '')
              .trim();

          if (reste.isNotEmpty) {
            description =
                reste[0].toUpperCase() + reste.substring(1);
          }
        }
      }
    }

    // Description identique au lieu
    if (description.isNotEmpty &&
        _normaliserTexte(description) == _normaliserTexte(lieu)) {
      description = '';
    }

    return {
      ...champs,
      'description': description,
      'lieu': lieu,
    };
  }

  static const String _promptOrganisation = '''
Tu es un assistant spécialisé dans les rapports de maintenance industrielle.

Le technicien dicte une intervention. Il utilise souvent des mots-clés pour
séparer les informations : « début », « fin », « machine », « description »
et « lieu ». Ces mots-clés servent uniquement à classer l'information :
ne les recopie jamais dans les valeurs.

Remplis exactement ces cinq champs :
- heure_debut : heure de début au format 24 h "HH:MM".
- heure_fin : heure de fin au format 24 h "HH:MM".
- machine : nom de la machine ou de l'équipement concerné, court et précis
  (ex : « Presse n° 3 », « Pompe de circulation »), sans verbe.
- description : description du travail réalisé, en phrases claires.
- lieu : endroit où se trouve la machine (ex : « Atelier B »,
  « Chaufferie »), sans verbe et sans nom d'équipement.

Règles pour les heures (très important) :
- Le technicien peut dire deux heures de suite, sans aucun mot-clé :
  « 7h30 11h00 », « 7 heures 30 11 heures », « de 7h30 à 11h00 »,
  « 7h30 jusqu'à 11h ». La PREMIÈRE heure est TOUJOURS l'heure de début
  et la SECONDE est TOUJOURS l'heure de fin.
- Avec un mot-clé, le mot-clé décide : « début 8h, fin 10h »,
  « commencé à 8h », « fini à 10h », « terminé à 10h ».
- Une seule heure sans mot-clé ni indice : c'est l'heure de début.
- Une durée (« pendant 2 heures », « 2h de travail ») n'est PAS une heure
  de début ou de fin : ne la mets pas dans ces champs.
- Conversions : "7h30" donne "07:30", "11h" donne "11:00",
  "11h00" donne "11:00", "8 heures 30" donne "08:30",
  "14h" donne "14:00", "huit heures et quart" donne "08:15",
  "midi" donne "12:00".
- Si l'heure de fin dite est plus petite que l'heure de début, c'est
  l'après-midi : ajoute 12 h (ex : « 11h 3h » donne "11:00" et "15:00").
- Si une heure n'est pas dite, mets une chaîne vide "".
- Les heures vont uniquement dans heure_debut et heure_fin, jamais dans
  la machine, la description ou le lieu.

Règles de classement :
- Quand un mot-clé est prononcé, ce qui suit va dans le champ
  correspondant, jusqu'au mot-clé suivant.
- Sans mot-clé, déduis le champ d'après le sens de la phrase : le nom de
  l'équipement va dans machine, le travail effectué dans description.
- Tout ce qui décrit le travail effectué va dans la description.

Règles anti-doublon (très important) :
- Chaque information n'apparaît que dans UN seul champ.
- La description donne les détails du travail réalisé. Elle ne commence
  pas par le nom de la machine et ne répète ni la machine ni le lieu.
- Le lieu contient uniquement l'endroit, jamais une phrase sur le travail.
- Si le technicien ne dicte qu'une courte phrase, mets la machine si elle
  est identifiable et laisse le reste de la description vide plutôt que
  de recopier.

Règles générales :
- N'invente aucune information.
- Si une information manque, laisse le champ vide.
- Corrige les erreurs évidentes de reconnaissance vocale sans changer le sens.
- Réponds en français.
- Réponds uniquement avec un objet JSON contenant exactement les clés
  machine, description, lieu, heure_debut et heure_fin.
''';
}
