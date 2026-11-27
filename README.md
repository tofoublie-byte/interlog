# InterLog

Journal de maintenance des interventions, avec dictée vocale (Groq/Whisper) et export PDF journalier.

## Fonctionnalités

- Ajout, modification et suppression d'interventions (machine, description, lieu, date, heures de début et de fin).
- Choix de la date dans le formulaire « Nouvelle intervention » (par défaut : aujourd'hui).
- Filtres : toutes les dates, aujourd'hui, cette semaine, ce mois, ou une journée précise choisie via l'icône calendrier de la barre supérieure.
- Dictée vocale : l'enregistrement est transcrit et structuré par l'API Groq (clé à configurer via l'icône ⚙️).
- Export du rapport journalier en PDF.

## Lancement

```bash
flutter pub get
flutter run
```
