
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_service.dart';
import 'groq_service.dart';
import 'pdf_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const InterLogApp());
}

class InterLogApp extends StatelessWidget {
  const InterLogApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'InterLog',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.indigo,
        ),
        scaffoldBackgroundColor: const Color(0xFFF0F3FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.indigo,
          foregroundColor: Colors.white,
          elevation: 2,
        ),
        floatingActionButtonTheme:
            const FloatingActionButtonThemeData(
          backgroundColor: Colors.indigo,
          foregroundColor: Colors.white,
        ),
      ),
      home: const HomePage(),
    );
  }
}

// --------------------------------------------------
// MODELE INTERVENTION
// --------------------------------------------------

class Intervention {
  final String machine;
  final String description;
  final DateTime date;
  final String location;
  final String startTime;
  final String endTime;

  Intervention({
    required this.machine,
    required this.description,
    required this.date,
    this.location = '',
    this.startTime = '',
    this.endTime = '',
  });

  int get durationMinutes {
    if (startTime.isEmpty || endTime.isEmpty) return 0;

    final minutesDebut = _enMinutes(startTime);
    final minutesFin = _enMinutes(endTime);

    // Heure mal formée : on évite de planter l'application
    if (minutesDebut == null || minutesFin == null) return 0;

    return minutesFin >= minutesDebut
        ? minutesFin - minutesDebut
        : 0;
  }

  // Convertit "HH:MM" en minutes, ou null si le format est invalide
  static int? _enMinutes(String valeur) {
    final morceaux = valeur.split(':');

    if (morceaux.length != 2) return null;

    final heures = int.tryParse(morceaux[0]);
    final minutes = int.tryParse(morceaux[1]);

    if (heures == null || minutes == null) return null;

    return heures * 60 + minutes;
  }
}

// --------------------------------------------------
// ACCUEIL
// --------------------------------------------------

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final List<Intervention> interventions = [];

  final GroqService groqService = GroqService();

  bool chargementTermine = false;

  String recherche = '';
  String filtreDate = 'Toutes';
  DateTime? dateChoisie;

  // --------------------------------------------------
  // CONFIGURATION GROQ
  // --------------------------------------------------

  Future<void> configurerCleGroq() async {
    final controller = TextEditingController();

    final cleExistante = await groqService.lireCle();

    if (!mounted) return;

    controller.text = cleExistante ?? '';

    final cle = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Configuration Groq'),
          content: TextField(
            controller: controller,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Clé API Groq',
              hintText: 'gsk_...',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(
                  dialogContext,
                  controller.text.trim(),
                );
              },
              child: const Text('Enregistrer'),
            ),
          ],
        );
      },
    );

    if (cle != null && cle.isNotEmpty) {
      await groqService.enregistrerCle(cle);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Clé Groq enregistrée sur le téléphone.'),
        ),
      );
    }

    controller.dispose();
  }

  @override
  void initState() {
    super.initState();
    chargerInterventions();
  }

  // --------------------------------------------------
  // CHARGEMENT DES INTERVENTIONS
  // --------------------------------------------------

  Future<void> chargerInterventions() async {
    final prefs = await SharedPreferences.getInstance();
    final donnees = prefs.getString('interventions');

    if (donnees != null) {
      final List<dynamic> liste = jsonDecode(donnees);

      if (!mounted) return;

      setState(() {
        interventions.addAll(
          liste.map((item) => Intervention(
            machine: item['machine'] ?? item['title'] ?? '',
            description: item['description'] ?? '',
            date: DateTime.parse(item['date']),
            location: item['location'] ?? '',
            startTime: item['startTime'] ?? '',
            endTime: item['endTime'] ?? '',
          )),
        );
      });
    }

    if (mounted) {
      setState(() {
        chargementTermine = true;
      });
    }
  }

  // --------------------------------------------------
  // SAUVEGARDE PERMANENTE
  // --------------------------------------------------

  Future<void> sauvegarderInterventions() async {
    final prefs = await SharedPreferences.getInstance();

    final donnees = interventions.map((item) {
      return {
        'machine': item.machine,
        'description': item.description,
        'date': item.date.toIso8601String(),
        'location': item.location,
        'startTime': item.startTime,
        'endTime': item.endTime,
      };
    }).toList();

    await prefs.setString(
      'interventions',
      jsonEncode(donnees),
    );
  }

  // --------------------------------------------------
  // DATE DU JOUR
  // --------------------------------------------------

  String get today {
    final now = DateTime.now();

    return '${now.day.toString().padLeft(2, '0')}/'
        '${now.month.toString().padLeft(2, '0')}/'
        '${now.year}';
  }

  // --------------------------------------------------
  // FORMATAGE DATE
  // --------------------------------------------------

  String formaterDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  // --------------------------------------------------
  // RECHERCHE ET FILTRES
  // --------------------------------------------------

  List<Intervention> get interventionsFiltrees {
    final maintenant = DateTime.now();

    final aujourdHui = DateTime(
      maintenant.year,
      maintenant.month,
      maintenant.day,
    );

    final debutSemaine = aujourdHui.subtract(
      Duration(days: aujourdHui.weekday - 1),
    );

    final debutMois = DateTime(
      maintenant.year,
      maintenant.month,
      1,
    );

    final texteRecherche = recherche.toLowerCase().trim();

    final resultat = interventions.where((intervention) {
      final correspondRecherche =
          intervention.machine.toLowerCase().contains(texteRecherche) ||
          intervention.description.toLowerCase().contains(texteRecherche) ||
          intervention.location.toLowerCase().contains(texteRecherche);

      if (!correspondRecherche) return false;

      final dateIntervention = DateTime(
        intervention.date.year,
        intervention.date.month,
        intervention.date.day,
      );

      if (filtreDate == 'Aujourd’hui') {
        return dateIntervention == aujourdHui;
      }

      if (filtreDate == 'Cette semaine') {
        return !dateIntervention.isBefore(debutSemaine) &&
            !dateIntervention.isAfter(aujourdHui);
      }

      if (filtreDate == 'Ce mois') {
        return dateIntervention.year == debutMois.year &&
            dateIntervention.month == debutMois.month;
      }

      if (filtreDate == 'Date choisie' && dateChoisie != null) {
        final jourChoisi = DateTime(
          dateChoisie!.year,
          dateChoisie!.month,
          dateChoisie!.day,
        );

        return dateIntervention == jourChoisi;
      }

      return true;
    }).toList();

    resultat.sort((a, b) => b.date.compareTo(a.date));

    return resultat;
  }

  // --------------------------------------------------
  // AJOUTER UNE INTERVENTION
  // --------------------------------------------------

  Future<void> ajouterIntervention() async {
    final result = await showDialog<Intervention>(
      context: context,
      builder: (dialogContext) {
        return const NewInterventionDialog();
      },
    );

    if (result != null && mounted) {
      setState(() {
        interventions.insert(0, result);
      });

      await sauvegarderInterventions();
    }
  }

  // --------------------------------------------------
  // MODIFIER UNE INTERVENTION
  // --------------------------------------------------

  Future<void> modifierIntervention(int index) async {
    final interventionActuelle = interventions[index];

    final result = await showDialog<Intervention>(
      context: context,
      builder: (dialogContext) {
        return NewInterventionDialog(
          initialIntervention: interventionActuelle,
        );
      },
    );

    if (result != null && mounted) {
      setState(() {
        interventions[index] = result;
      });

      await sauvegarderInterventions();
    }
  }

  // --------------------------------------------------
  // SUPPRIMER UNE INTERVENTION
  // --------------------------------------------------

  Future<void> supprimerIntervention(int index) async {
    final intervention = interventions[index];

    final confirmation = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Supprimer cette intervention ?'),
          content: Text(
            'Veux-tu vraiment supprimer "${intervention.machine}" ?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Supprimer'),
            ),
          ],
        );
      },
    );

    if (confirmation == true && mounted) {
      setState(() {
        interventions.removeAt(index);
      });

      await sauvegarderInterventions();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Intervention supprimée.'),
          ),
        );
      }
    }
  }

  // --------------------------------------------------
  // CHOISIR UNE DATE A AFFICHER
  // --------------------------------------------------

  Future<void> choisirDateAffichage() async {
    final maintenant = DateTime.now();

    final date = await showDatePicker(
      context: context,
      initialDate: dateChoisie ?? maintenant,
      firstDate: DateTime(2020),
      lastDate: DateTime(maintenant.year + 5),
      helpText: 'Charger les interventions du jour',
      cancelText: 'Annuler',
      confirmText: 'Afficher',
    );

    if (date == null || !mounted) return;

    setState(() {
      dateChoisie = date;
      filtreDate = 'Date choisie';
    });
  }

  // --------------------------------------------------
  // EXPORT PDF JOURNALIER
  // --------------------------------------------------

  Future<void> exporterRapportJournalier() async {
    final maintenant = DateTime.now();

    final date = await showDatePicker(
      context: context,
      initialDate: maintenant,
      firstDate: DateTime(2020),
      lastDate: DateTime(maintenant.year + 5),
      helpText: 'Choisir la journée du rapport',
      cancelText: 'Annuler',
      confirmText: 'Créer le PDF',
    );

    if (date == null || !mounted) return;

    try {
      await PdfService.genererRapportJournalier(
        date,
        interventions,
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur lors de la création du PDF : $e'),
        ),
      );
    }
  }

  // --------------------------------------------------
  // AFFICHAGE
  // --------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final liste = interventionsFiltrees;

    return Scaffold(
      resizeToAvoidBottomInset: false,

     
appBar: AppBar(
  title: const Text(
    'InterLog',
    style: TextStyle(fontWeight: FontWeight.bold),
  ),
  actions: [
    IconButton(
      tooltip: 'Exporter un rapport PDF',
      icon: const Icon(Icons.picture_as_pdf),
      onPressed: exporterRapportJournalier,
    ),
    IconButton(
      tooltip: 'Configurer Groq',
      icon: const Icon(Icons.settings),
      onPressed: configurerCleGroq,
    ),
    IconButton(
      tooltip: 'Choisir une date',
      icon: const Icon(Icons.calendar_month),
      onPressed: choisirDateAffichage,
    ),
  ],
),


      body: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            const SizedBox(height: 5),

            Text(
              'Journal de maintenance du $today',
              style: TextStyle(
                color: Colors.indigo.shade700,
                fontWeight: FontWeight.w500,
              ),
            ),

            const SizedBox(height: 6),

            // COMPTEUR
            Card(
              elevation: 2,
              color: Colors.indigo.shade50,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 25,
                      backgroundColor: Colors.indigo.shade100,
                      child: Icon(
                        Icons.assignment_outlined,
                        size: 20,
                        color: Colors.indigo.shade700,
                      ),
                    ),

                    const SizedBox(width: 6),

                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          '${interventions.length}',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.indigo.shade900,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Interventions',
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 6),

         //   // TITRE
         ///   Text(
         //     'Historique des interventions',
         //     style: TextStyle(
         //       fontSize: 20,
         //       fontWeight: FontWeight.bold,
         //       color: Colors.indigo.shade900,
         //     ),
        //    ),

            const SizedBox(height: 10),

            // BARRE DE RECHERCHE
            TextField(
              decoration: InputDecoration(
                hintText: 'Rechercher une intervention...',
                prefixIcon: const Icon(
                  Icons.search,
                  color: Colors.indigo,
                ),
                suffixIcon: recherche.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          setState(() {
                            recherche = '';
                          });
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: Colors.indigo.shade100,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                    color: Colors.indigo,
                    width: 2,
                  ),
                ),
                filled: true,
                fillColor: Colors.white,
              ),
              onChanged: (valeur) {
                setState(() {
                  recherche = valeur;
                });
              },
            ),

            const SizedBox(height: 10),

            // FILTRE PAR DATE
            Row(
              children: [
                const Icon(
                  Icons.filter_list,
                  color: Colors.indigo,
                ),

                const SizedBox(width: 10),

                const Text('Période :'),

                const SizedBox(width: 10),

                Expanded(
                  child: DropdownButton<String>(
                    value: filtreDate,
                    isExpanded: true,
                    underline: const SizedBox(),
                    items: [
                      const DropdownMenuItem(
                        value: 'Toutes',
                        child: Text('Toutes les dates'),
                      ),
                      const DropdownMenuItem(
                        value: 'Aujourd’hui',
                        child: Text('Aujourd’hui'),
                      ),
                      const DropdownMenuItem(
                        value: 'Cette semaine',
                        child: Text('Cette semaine'),
                      ),
                      const DropdownMenuItem(
                        value: 'Ce mois',
                        child: Text('Ce mois'),
                      ),
                      DropdownMenuItem(
                        value: 'Date choisie',
                        child: Text(
                          dateChoisie == null
                              ? 'Date choisie'
                              : 'Journée du ${formaterDate(dateChoisie!)}',
                        ),
                      ),
                    ],
                    onChanged: (valeur) {
                      if (valeur != null) {
                        setState(() {
                          filtreDate = valeur;
                        });
                      }
                    },
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // LISTE DES INTERVENTIONS
            Expanded(
              child: !chargementTermine
                  ? const Center(
                      child: CircularProgressIndicator(),
                    )
                  : liste.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.search_off,
                                size: 55,
                                color: Colors.grey.shade400,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                interventions.isEmpty
                                    ? 'Aucune intervention enregistrée'
                                    : 'Aucun résultat trouvé',
                                style: TextStyle(
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          itemCount: liste.length,
                          itemBuilder: (context, index) {
                            final intervention = liste[index];

                            final indexOriginal =
                                interventions.indexOf(intervention);
///////////////////////////////////////////////
                            
return Card(
  margin: const EdgeInsets.only(bottom: 12),
  elevation: 2,
  color: Colors.white,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
    side: BorderSide(
      color: Colors.indigo.shade100,
    ),
  ),
  child: Padding(
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [

        // ICONE, TITRE, DATE ET HEURE
       
// ICONE ET DATE / HEURE
Row(
  crossAxisAlignment: CrossAxisAlignment.center,
  children: [
    CircleAvatar(
      radius: 23,
      backgroundColor: Colors.indigo.shade50,
      child: Icon(
        Icons.build,
        size: 25,
        color: Colors.indigo.shade700,
      ),
    ),

    const SizedBox(width: 16),

    

Expanded(
  child: Row(
    children: [
      Icon(
        Icons.calendar_today,
        size: 15,
        color: Colors.indigo.shade400,
      ),
      const SizedBox(width: 5),
      Text(
        formaterDate(intervention.date),
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(width: 10),
      if (intervention.startTime.isNotEmpty) ...[
        Icon(
          Icons.access_time,
          size: 15,
          color: Colors.orange.shade700,
        ),
        const SizedBox(width: 4),
        Flexible(
          child: 
        Text(
  '${intervention.startTime} - ${intervention.endTime}',
  maxLines: 1,
  softWrap: false,
  style: const TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
  ),
),
        ),
      ],
    ],
  ),
),


  ],
),

 // LIEU EN DESSUS
        if (intervention.location.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 17,
                color: Colors.teal.shade600,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  intervention.location,
                  style: TextStyle(
                    color: Colors.teal.shade800,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ],
// MACHINE SUR TOUTE LA LARGEUR
const SizedBox(height: 12),
Text(
  intervention.machine,
  style: TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.bold,
    color: Colors.indigo.shade900,
  ),
),


       

        // DESCRIPTION EN DESSOUS
        const SizedBox(height: 10),
        Text(
          intervention.description.isEmpty
              ? 'Aucune description'
              : intervention.description,
          style: const TextStyle(
            fontSize: 14,
            height: 1.4,
            color: Colors.black87,
          ),
        ),

        // DURÉE
        if (intervention.durationMinutes > 0) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'Durée : '
                '${intervention.durationMinutes ~/ 60} h '
                '${(intervention.durationMinutes % 60).toString().padLeft(2, '0')} min',
                style: TextStyle(
                  color: Colors.green.shade800,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],

        const Divider(height: 24),

        // BOUTONS
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton.icon(
              onPressed: () {
                modifierIntervention(indexOriginal);
              },
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Modifier'),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: () {
                supprimerIntervention(indexOriginal);
              },
              icon: const Icon(Icons.delete_outline),
              label: const Text('Supprimer'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.red,
              ),
            ),
          ],
        ),
      ],
    ),
  ),
);

                            /////////////////////////////
                          },
                        ),
            ),
          ],
        ),
      ),

      floatingActionButton: FloatingActionButton.extended(
        onPressed: chargementTermine
            ? ajouterIntervention
            : null,
        icon: const Icon(Icons.add),
        label: const Text('Nouvelle intervention'),
      ),
    );
  }
}

// --------------------------------------------------
// FORMULAIRE AJOUT / MODIFICATION
// --------------------------------------------------

class NewInterventionDialog extends StatefulWidget {
  final Intervention? initialIntervention;

  const NewInterventionDialog({
    super.key,
    this.initialIntervention,
  });

  @override
  State<NewInterventionDialog> createState() =>
      _NewInterventionDialogState();
}

class _NewInterventionDialogState
    extends State<NewInterventionDialog> {

  final machineController = TextEditingController();
  final descriptionController = TextEditingController();
  final lieuController = TextEditingController();
  final GroqService groqService = GroqService();
  final VoiceService voiceService = VoiceService();

  bool traitementEnCours = false;
  bool enregistrementEnCours = false;
  bool animationMicro = false;

  String? cheminAudio;
  String transcriptionEnCours = '';

  TimeOfDay heureDebut = TimeOfDay.now();
  TimeOfDay heureFin = TimeOfDay.now();

  DateTime dateSelectionnee = DateTime.now();

  bool get modeModification =>
      widget.initialIntervention != null;

  @override
  void initState() {
    super.initState();

    final intervention = widget.initialIntervention;

    if (intervention != null) {
      machineController.text = intervention.machine;
      descriptionController.text = intervention.description;
      lieuController.text = intervention.location;

      heureDebut = lireHeure(intervention.startTime);
      heureFin = lireHeure(intervention.endTime);

      dateSelectionnee = intervention.date;
    }
  }

  // --------------------------------------------------
  // CHOIX DE LA DATE
  // --------------------------------------------------

  Future<void> choisirDate() async {
    final maintenant = DateTime.now();

    final date = await showDatePicker(
      context: context,
      initialDate: dateSelectionnee,
      firstDate: DateTime(2020),
      lastDate: DateTime(maintenant.year + 5),
      helpText: 'Choisir la date de l\'intervention',
      cancelText: 'Annuler',
      confirmText: 'Valider',
    );

    if (date != null && mounted) {
      setState(() {
        dateSelectionnee = date;
      });
    }
  }

  // --------------------------------------------------
  // LIRE UNE HEURE
  // --------------------------------------------------

  TimeOfDay lireHeure(String valeur) {
    final morceaux = valeur.split(':');

    if (morceaux.length == 2) {
      final heure = int.tryParse(morceaux[0]);
      final minute = int.tryParse(morceaux[1]);

      if (heure != null &&
          minute != null &&
          heure >= 0 &&
          heure <= 23 &&
          minute >= 0 &&
          minute <= 59) {
        return TimeOfDay(hour: heure, minute: minute);
      }
    }

    // Valeur vide ou invalide : heure actuelle
    return TimeOfDay.now();
  }

  // --------------------------------------------------
  // FORMATER UNE HEURE
  // --------------------------------------------------

  String formaterHeure(TimeOfDay heure) {
    return '${heure.hour.toString().padLeft(2, '0')}:'
        '${heure.minute.toString().padLeft(2, '0')}';
  }

  // --------------------------------------------------
  // CHOIX DES HEURES
  // --------------------------------------------------

  Future<void> choisirHeure(bool debut) async {
    final heure = await showTimePicker(
      context: context,
      initialTime: debut ? heureDebut : heureFin,
      builder: (contexte, enfant) {
        return MediaQuery(
          data: MediaQuery.of(contexte).copyWith(
            alwaysUse24HourFormat: true,
          ),
          child: enfant!,
        );
      },
    );

    if (heure != null && mounted) {
      setState(() {
        if (debut) {
          heureDebut = heure;
        } else {
          heureFin = heure;
        }
      });
    }
  }

  // --------------------------------------------------
  // ENREGISTREMENT VOCAL
  // --------------------------------------------------

  Future<void> basculerEnregistrement() async {
    if (traitementEnCours) return;

    try {
      if (!enregistrementEnCours) {
        await voiceService.startRecording();

        if (!mounted) return;

        setState(() {
          enregistrementEnCours = true;
        });

        return;
      }

      final chemin = await voiceService.stopRecording();

      if (!mounted) return;

      setState(() {
        enregistrementEnCours = false;
        traitementEnCours = true;
      });

      if (chemin == null || chemin.isEmpty) {
        throw Exception('Aucun enregistrement récupéré.');
      }

      final transcription =
          await groqService.transcrireAudio(chemin);

      if (!mounted) return;

      if (transcription.trim().isEmpty) {
        throw Exception('Aucune parole détectée.');
      }

      setState(() {
        transcriptionEnCours = transcription;
        traitementEnCours = false;
      });

      final utiliserTexte = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Texte reconnu'),
          content: SingleChildScrollView(
            child: SelectableText(transcriptionEnCours),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context, false);
              },
              child: const Text('Recommencer'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(context, true);
              },
              child: const Text('Utiliser ce texte'),
            ),
          ],
        ),
      );

      if (!mounted) return;

      if (utiliserTexte == false) {
        await voiceService.startRecording();

        if (!mounted) return;

        setState(() {
          enregistrementEnCours = true;
        });

        return;
      }

      if (utiliserTexte != true) return;

      setState(() {
        traitementEnCours = true;
      });

      final champs =
          await groqService.organiserIntervention(transcription);

      if (!mounted) return;

      final debutVocal = champs['heure_debut'] ?? '';
      final finVocale = champs['heure_fin'] ?? '';

      setState(() {
        machineController.text = champs['machine'] ?? '';
        descriptionController.text =
            champs['description'] ?? '';
        lieuController.text = champs['lieu'] ?? '';

        if (debutVocal.isNotEmpty) {
          heureDebut = lireHeure(debutVocal);
        }

        if (finVocale.isNotEmpty) {
          heureFin = lireHeure(finVocale);
        } else if (debutVocal.isNotEmpty) {
          // Fin non dictée : on évite une fin avant le début
          final debutMinutes =
              heureDebut.hour * 60 + heureDebut.minute;
          final finMinutes =
              heureFin.hour * 60 + heureFin.minute;

          if (finMinutes < debutMinutes) {
            heureFin = heureDebut;
          }
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            debutVocal.isNotEmpty || finVocale.isNotEmpty
                ? 'Intervention préparée par Groq (heures comprises) !'
                : 'Intervention préparée par Groq !',
          ),
        ),
      );

    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erreur : $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          traitementEnCours = false;
        });
      }
    }
  }

  // --------------------------------------------------
  // LIBÉRATION DES RESSOURCES
  // --------------------------------------------------

  @override
  void dispose() {
    machineController.dispose();
    descriptionController.dispose();
    lieuController.dispose();
    voiceService.dispose();

    super.dispose();
  }

  // --------------------------------------------------
  // ENREGISTREMENT
  // --------------------------------------------------

  void enregistrer() {
    final machine = machineController.text.trim();

    if (machine.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Veuillez saisir la machine.'),
        ),
      );
      return;
    }

    final debut = formaterHeure(heureDebut);
    final fin = formaterHeure(heureFin);

    final debutMinutes =
        heureDebut.hour * 60 + heureDebut.minute;

    final finMinutes =
        heureFin.hour * 60 + heureFin.minute;

    if (finMinutes < debutMinutes) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'L’heure de fin doit être après l’heure de début.',
          ),
        ),
      );
      return;
    }

    Navigator.pop(
      context,
      Intervention(
        machine: machine,
        description: descriptionController.text.trim(),
        location: lieuController.text.trim(),
        startTime: debut,
        endTime: fin,
        date: DateTime(
          dateSelectionnee.year,
          dateSelectionnee.month,
          dateSelectionnee.day,
        ),
      ),
    );
  }

  // --------------------------------------------------
  // BRIQUES VISUELLES (relief)
  // --------------------------------------------------

  // Carte blanche surélevée qui porte un champ
  Widget _carteRelief({required Widget child}) {
    return Material(
      color: Colors.white,
      elevation: 6,
      shadowColor: Colors.black.withAlpha(140),
      borderRadius: BorderRadius.circular(16),
      child: child,
    );
  }

  // Pastille colorée avec une icône
  Widget _pastille(IconData icone, Color couleur) {
    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: couleur.withAlpha(35),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icone, size: 20, color: couleur),
    );
  }

  // Ligne de date de l'intervention
  Widget _ligneDate() {
    return _carteRelief(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: choisirDate,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 8,
          ),
          child: Row(
            children: [
              _pastille(
                Icons.calendar_today_outlined,
                Colors.blue.shade700,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Date de l’intervention',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.blue.shade700.withAlpha(35),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${dateSelectionnee.day.toString().padLeft(2, '0')}/'
                      '${dateSelectionnee.month.toString().padLeft(2, '0')}/'
                      '${dateSelectionnee.year}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Colors.blue.shade700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Ligne d'heure (début ou fin)
  Widget _ligneHeure({
    required String libelle,
    required TimeOfDay heure,
    required IconData icone,
    required Color couleur,
    required bool debut,
  }) {
    return _carteRelief(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => choisirHeure(debut),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 8,
          ),
          child: Row(
            children: [
              _pastille(icone, couleur),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  libelle,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: couleur.withAlpha(35),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  formaterHeure(heure),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: couleur,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Champ texte en relief
  Widget _champTexte({
    required TextEditingController controller,
    required String libelle,
    required String indice,
    required IconData icone,
    required Color couleur,
    int minLines = 1,
    int maxLines = 1,
  }) {
    return _carteRelief(
      child: TextField(
        controller: controller,
        minLines: minLines,
        maxLines: maxLines,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: libelle,
          hintText: indice,
          labelStyle: TextStyle(
            color: couleur,
            fontWeight: FontWeight.w600,
          ),
          floatingLabelStyle: TextStyle(
            color: couleur,
            fontWeight: FontWeight.bold,
          ),
          prefixIcon: Icon(icone, color: couleur),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: couleur, width: 2),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------
  // INTERFACE DU FORMULAIRE
  // --------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: 6,
        vertical: 16,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.indigo.shade800,
                Colors.indigo.shade500,
                Colors.blue.shade400,
              ],
            ),
            borderRadius: BorderRadius.circular(26),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(100),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [

              // EN-TÊTE
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
                child: Row(
                  children: [
                    const Icon(
                      Icons.build_circle,
                      color: Colors.white,
                      size: 30,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        modeModification
                            ? 'Modifier l’intervention'
                            : 'Nouvelle intervention',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // CHAMPS
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                  child: Column(
                    children: [

                      // DICTÉE
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: traitementEnCours
                              ? null
                              : basculerEnregistrement,
                          icon: traitementEnCours
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  enregistrementEnCours
                                      ? Icons.stop_circle
                                      : Icons.mic,
                                  size: 26,
                                ),
                          label: Text(
                            traitementEnCours
                                ? 'Analyse par Groq...'
                                : enregistrementEnCours
                                    ? 'Arrêter l’enregistrement'
                                    : 'Dicter une intervention',
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: enregistrementEnCours
                                ? Colors.red.shade700
                                : Colors.deepOrange.shade500,
                            foregroundColor: Colors.white,
                            elevation: 6,
                            shadowColor: Colors.black,
                            padding: const EdgeInsets.symmetric(
                              vertical: 13,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 10),

                      // DATE DE L'INTERVENTION
                      _ligneDate(),

                      const SizedBox(height: 8),

                      // HEURE DE DÉBUT
                      _ligneHeure(
                        libelle: 'Heure de début',
                        heure: heureDebut,
                        icone: Icons.play_circle_outline,
                        couleur: Colors.green.shade700,
                        debut: true,
                      ),

                      const SizedBox(height: 8),

                      // HEURE DE FIN
                      _ligneHeure(
                        libelle: 'Heure de fin',
                        heure: heureFin,
                        icone: Icons.stop_circle_outlined,
                        couleur: Colors.red.shade600,
                        debut: false,
                      ),

                      const SizedBox(height: 8),

                      // MACHINE
                      _champTexte(
                        controller: machineController,
                        libelle: 'Machine',
                        indice: 'Ex : Presse n° 3',
                        icone: Icons.precision_manufacturing,
                        couleur: Colors.indigo.shade700,
                      ),

                      const SizedBox(height: 8),

                      // DESCRIPTION
                      _champTexte(
                        controller: descriptionController,
                        libelle: 'Description',
                        indice: 'Décrire le travail effectué...',
                        icone: Icons.notes,
                        couleur: Colors.deepPurple.shade600,
                        minLines: 3,
                        maxLines: 5,
                      ),

                      const SizedBox(height: 8),

                      // LIEU
                      _champTexte(
                        controller: lieuController,
                        libelle: 'Lieu',
                        indice: 'Ex : Atelier B',
                        icone: Icons.location_on_outlined,
                        couleur: Colors.teal.shade700,
                      ),
                    ],
                  ),
                ),
              ),

              // BOUTONS
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.pop(context),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            vertical: 13,
                          ),
                        ),
                        child: const Text(
                          'Annuler',
                          style: TextStyle(fontSize: 16),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: enregistrer,
                        icon: const Icon(Icons.check_circle),
                        label: const Text('Enregistrer'),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.indigo.shade800,
                          elevation: 6,
                          shadowColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                            vertical: 13,
                          ),
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
