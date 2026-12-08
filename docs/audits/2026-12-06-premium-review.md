# Revue premium complète de Soma Flight iOS (2026-12-06)

Grille : `Soma_Tools/penpot-lab/docs/ios-premium-checklist.md`, sections 2 à 12 et matrice de validation par écran (section 14). C'est la même grille que l'audit du 2026-11-18 (`2026-11-18-premium-checklist-audit.md`).

Priorités (section 14 de la grille) :

- **P0, fiabilité** : perte de données, achat en double, action sans retour, erreur sans issue.
- **P1, cohérence** : les mêmes décisions donnent le même résultat partout.
- **P2, adaptation** : grandes polices, VoiceOver, contraste, traduction.
- **P3, signature** : détails de marque et de finition.

Base auditée : `main` au commit `b703582d`, plus les changements non commités de FL-29 (Live Activity). Depuis l'audit du 18 novembre (`041ffdc`), 50 commits ont touché 206 fichiers : achat intégré Soma Flight Pro, toasts avec Annuler, suppression au Passeport avec Annuler, morph du bouton Ajouter, pastille d'onglets, Live Activity, outils de voyage.

Méthode :

- Quatre lectures du code en parallèle, une par famille de sections :
  - états et réseau (préfixe S) ;
  - boutons, navigation et formulaires (préfixe B) ;
  - accessibilité, mouvement et verre (préfixe X) ;
  - fondations, listes, textes, paywall et catalogue (préfixe F).
- Chaque lecture a d'abord vérifié que les corrections du 18 novembre tiennent encore.
- Les P0 ont été relus dans le code avant d'être retenus (S1, S3, B2 et B3 confirmés ligne par ligne).
- Passe visuelle sur simulateur **non faite** : la compilation Debug passe (`** BUILD SUCCEEDED **`), mais le simulateur « iPhone » n'existe pas sur ce Mac et la règle interdit d'en créer un. Le seul iPhone disponible, « iPhone Duo », était utilisé par une autre session. Les constats marqués « non vérifié » attendent cette passe.

Les chemins sont relatifs à `Packages/FlightKit/Sources/FlightKit/`, sauf mention contraire. Quand deux lectures ont trouvé le même défaut, il est compté une fois, sous l'ID gardé, avec l'autre ID entre parenthèses.

## Résumé

| Priorité | Nombre | Thèmes |
|---|---|---|
| P0 | 6 | Achat en double sur le paywall, Pro payé mais bloqué par la limite gratuite, suppression muette au Passeport, Annuler mort après l'arrière-plan, connexion Apple et Google sans état en cours, objectif de statut supprimé sans filet |
| P1 | 24 | Toasts (Annuler perdu, connexion sans bouton), hors ligne incohérent entre onglets, widgets sans âge, éditeurs sans garde, Close, Cancel et Done mélangés, contrôles non imposés en CI, tokens peu utilisés |
| P2 | 16 | Contraste des couleurs de retard et de l'accent, paywall et rapports en grandes polices, paysage iPhone, 12 chaînes non traduites, textes impossibles à traduire |
| P3 | 9 | Haptique en double, verre sur des pastilles d'information, zoom de transition mort, Smart Invert, petits champs |
| **Total** | **55** | |

Verdict : le socle posé le 18 novembre tient (composants partagés, états de My Flights, formulaires modèles). Les défauts viennent surtout du code ajouté depuis : le paywall et le système de toasts avec Annuler concentrent 5 des 6 P0. Avant de soumettre la version avec achat intégré, il faut corriger S3 et S4 au minimum : S3 fait payer deux fois, S4 laisse un client payant bloqué.

## P0, fiabilité

**S3 (F1). Le paywall propose d'acheter à quelqu'un qui a déjà Pro.** `Purchases/PaywallView.swift:82` et `:95`.
- La carte « Tu as Soma Flight Pro » s'affiche quand `serverPlan.isPro` est vrai, mais la zone d'achat ne se cache que si `store.access.isPro` est vrai.
- Scénario : Pro acheté avec un autre compte Apple, ou accordé à la main. Le paywall montre « Tu as Soma Flight Pro » et, dessous, « Commencer l'essai gratuit, puis 34,99 € par an ». Un tap achète un second abonnement.
- Correctif : n'afficher `actionArea` que si l'utilisateur n'est Pro ni sur l'appareil ni sur le compte (sauf juste après un achat réussi).

**S4 (F2). Pro payé, toujours bloqué par la limite des 3 vols.** `Purchases/ProStore.swift` (sync serveur), `UI/ErrorBanner.swift:72`.
- L'achat réussit, mais la sync vers le serveur échoue (réseau faible). L'échec est seulement journalisé. Le serveur garde la limite gratuite.
- Suivre un 4e vol affiche « Passer à Pro », qui ouvre « Tu as Pro » : une boucle sans sortie jusqu'à une resync au retour au premier plan.
- Correctif : sur une erreur de limite alors que l'appareil est Pro, resynchroniser puis réessayer. Afficher « Pro pas encore synchronisé · Réessayer » dans Réglages.

**S1. Un vol tout juste atterri ne se supprime pas du Passeport, sans rien dire.** `Stores/PassportStore.swift:59`, `App/HomeModel.swift:862`, `UI/Screens/Passport/PassportCards.swift:372-381`.
- Le Passeport montre aussi les vols suivis atterris mais pas encore archivés. Chaque ligne offre Supprimer.
- `deletePastFlightWithUndo` cherche le vol avec `passport.flight(id)`, qui ne lit que l'historique archivé (`all`). Sur une ligne atterrie, la garde sort : pas de toast, pas d'haptique, la ligne reste.
- Correctif : sur ces lignes, cacher Supprimer ou le remplacer par « Ne plus suivre ».

**S2. Annuler ne marche plus après un passage en arrière-plan.** `UI/Shell/ShellChrome.swift:488`, `App/HomeModel.swift:835-855`.
- On retire un vol, on change d'app dans les 5 s, on revient. Le retrait est déjà parti au serveur (`commitPendingUnfollows` au passage en arrière-plan), mais le toast « Retiré AF 84 · Annuler » est encore là. Annuler ne fait rien.
- Correctif : fermer le toast quand les retraits en attente sont envoyés.

**B1. Connexion Apple et Google sans état « en cours ».** `UI/Screens/SignInView.swift:145` et `:325`, `Stores/SessionStore.swift:160-181`.
- Après la feuille Apple, l'échange du jeton avec Supabase tourne sans indicateur : l'écran ne bouge pas. Le bouton Google se retouche pendant l'OAuth et lance un second flux.
- Les spinners existent pour l'e-mail (`SignInView.swift:219, 241`), pas pour Apple ni Google.
- Correctif : un état `signingIn` dans `SessionStore`, un spinner dans le bouton touché, les trois boutons désactivés.

**B2. Supprimer un objectif de statut : ni confirmation ni Annuler.** `UI/Screens/Passport/PassportTools.swift:88-91`.
- `store.remove(program.id)` puis `dismiss()` immédiats. Nom, compagnies et objectifs sont perdus.
- Correctif : `.confirmDestructive(...)`, comme la suppression d'un numéro de fidélité.

## P1, cohérence

### Toasts et Annuler

**B10 (S12). Un second toast efface l'Annuler du premier.** `App/HomeModel.swift:763-784`. On retire A puis B dans les 5 s : le toast de B remplace celui de A, mais le minuteur de A continue. A part au serveur sans Annuler visible. Correctif : un toast groupé (« 2 vols retirés · Annuler »), ou valider aussitôt le retrait remplacé.

**X1 (B15). Annuler quasi inutilisable avec VoiceOver.** `HomeModel.swift:105` (5 s fixes), `:775` (l'annonce ne cite pas Annuler), `MyFlightRow.swift:377-418` (aucune action d'accessibilité). La suppression au Passeport n'a plus de confirmation depuis faa79159 : un utilisateur VoiceOver perd le vol s'il n'atteint pas le toast à temps. Correctif : garder le toast tant que VoiceOver est actif, ajouter « Annuler » à l'annonce et en `.accessibilityAction(named:)`.

**S7. « Reconnecte-toi » sans bouton Se connecter.** `App/HomeModel.swift:893` et `:909`. Le toast est une impasse, et le vol revient dans la liste. Passeport, Recherche et la fiche vol n'essaient pas non plus de rafraîchir la session en silence, contrairement à My Flights et Friends (`HomeModel.swift:526-527`). Correctif : une action Se connecter sur le toast, et le même rafraîchir-et-réessayer dans les stores Passeport et Recherche.

**B11. Retrait en attente perdu en quittant l'app Mac.** `UI/Shell/ShellChrome.swift:488` n'envoie qu'en `.background`, que Cmd-Q et la fermeture de la dernière fenêtre ne déclenchent pas (`Apps/macOS/SomaFlightMacApp.swift:11`). Une déconnexion pendant la fenêtre abandonne aussi le retrait sans rien dire (`HomeModel.swift:903`). Correctif : valider dans `applicationWillTerminate` et avant `signOut`.

**S6. Les retraits envoyés en arrière-plan peuvent ne pas aboutir.** `UI/Shell/ShellChrome.swift:488`. Simple `Task`, sans demande de temps d'arrière-plan (l'import en demande, `ImportNotifier.swift:63`). Si iOS suspend l'app, le vol revient au lancement suivant. Correctif : `beginBackgroundTask` autour de l'envoi, et garder un échec pour le retour au premier plan.

**S5. Supprimer un vol passé ne supporte pas une nouvelle tentative.** `Services/Supabase/SupabaseHistoryService.swift:130`, `App/HomeModel.swift:886-897`. La suppression arrive au serveur mais la réponse se perd : la ligne revient avec Réessayer, qui reçoit « introuvable », et la ligne fantôme revient encore. Correctif : traiter « introuvable » comme un succès.

**B12. Trois façons de supprimer un vol du Passeport.** Liste : Annuler dans un toast (`PassportCards.swift:295`). Éditeur : dialogue puis suppression immédiate sans Annuler (`PastFlightEditor.swift:421-435`). Correctif : l'éditeur se ferme puis appelle `deletePastFlightWithUndo`.

### Hors ligne et fraîcheur

**S8. Le Passeport reste « hors ligne » après le retour du réseau.** `App/HomeModel.swift:533-538`, `Stores/PassportStore.swift:162-177`. `refreshAfterReconnect` et `sceneDidBecomeActive` rechargent My Flights, Friends et les réglages de notification, pas le Passeport. Pas de garde de génération sur son chargement (non vérifié en pratique). Correctif : recharger le Passeport dans les deux, ajouter la garde.

**S9. Friends montre sa copie hors ligne sans âge, sous une erreur ambre.** `UI/Screens/Friends/FriendsView.swift:109`. La date enregistrée n'est jamais affichée. Hors ligne prend la bannière ambre au lieu de la pastille calme de Home et Passeport. C'est une rechute de E12. Correctif : pastille hors ligne plus badge « mis à jour il y a X ».

**S10. Des bannières promettent « la dernière mise à jour » sans rien à l'écran.** `UI/ErrorBanner.swift:39` met `hasContent` à vrai par défaut. Cas : page d'invitation (`Friends/FriendParts.swift:256`, sans Réessayer), `FriendParts.swift:233`, `SettingsView.swift:235`, liste des aéroports (`AirportsListStore.swift:145`, non vérifié). C'est une rechute de E8. Correctif : rendre `hasContent` obligatoire, ajouter Réessayer sur l'invitation.

**S11. Les widgets n'affichent jamais l'âge de leurs données.** `Apps/Widgets/FlightWidgets.swift`. Le snapshot garde son heure d'écriture, aucun widget ne la lit. Après des heures sans lancer l'app, porte, statut et heures ont l'air en direct. La Montre, elle, affiche l'âge. Correctif : « Mis à jour il y a 2 h », ou statut atténué passé un seuil.

### Paywall et connexion

**F3. Le message de limite contredit son bouton.** `UI/DelayColor.swift:42` avec `ErrorBanner.swift:75` : « Retires-en un pour en suivre un autre » à côté de « Passer à Pro ». Correctif : une variante du texte qui cite Pro.

**F4 (B16). Compte App Review : un mauvais mot de passe affiche le message du lien e-mail.** `UI/Screens/SignInView.swift:194-201` et `:297`. Le relecteur Apple voit « Le lien n'est pas parti » et « Contacter le support » au sujet du lien. Correctif : un état `.passwordFailed` avec « Mot de passe incorrect ».

**B7. Échec d'envoi du lien : deux erreurs à l'écran.** `SignInView.swift:141` et `:203-214`. La bannière générique en haut plus le message sous le champ. La bannière reste pendant qu'on retape. Correctif : ne pas remplir `session.error` sur le chemin e-mail.

**B8. Champ e-mail de connexion sans touche Envoyer.** `SignInView.swift:181-193`. Rien n'explique pourquoi le bouton est désactivé pour une adresse invalide. Correctif : `.submitLabel(.send)` et une ligne d'aide.

### Formulaires et boutons

**B3. Éditeur d'objectif de statut sans garde des modifications.** `PassportTools.swift:101-102` : Annuler appelle `dismiss()`, un glissement jette tout. Seul éditeur hors de la règle I2. Correctif : `.guardsUnsavedChanges(isDirty:)` et `CancelButton()`.

**B4. Copier le code ami sans retour dans Ajouter un ami.** `UI/Screens/Friends/FriendsView.swift:416`, cible d'environ 20 pt. La même action dans `FriendCodeRow.swift:126-136` passe à une coche « Copié ». Correctif : reprendre ce motif, avec `.minTapTarget()`.

**B5. Ajouter un ami : Envoyer sans chargement, champ non configuré.** `FriendsView.swift:429-438` et `:387`. Pas de spinner, pas de `submitLabel(.send)`, pas de `keyboardType(.asciiCapable)`. Le message d'échec reste pendant qu'on retape. « Make Another Link » fait moins de 44 pt. Correctif : `.loadingButton`, `.minTapTarget()`, effacer le résultat à la saisie.

**B6. « Nouveau code ami » sans confirmation.** `UI/Screens/Friends/FriendCodeRow.swift:90`. L'ancien code, déjà partagé, cesse de marcher sans prévenir. Correctif : `.confirmDestructive` avec « Ton ancien code ne marchera plus ».

**B9. Bouton Ajouter de la recherche : taille instable, cible de 30 pt.** `UI/Screens/SearchView.swift:641-668`. Ajouter, puis spinner, puis « Ajouté » : trois largeurs, la ligne bouge. La ligne s'ouvre par `onTapGesture`, sans état pressé. Correctif : largeur minimale fixée sur « Ajouté », `.minTapTarget()`, ligne en `Button` avec `CardPressStyle`.

**B13. Fermer, Annuler, Terminé : sens mélangés.** X à gauche pour Paywall et Travel Documents, X à droite pour Ajouter un ami (`FriendsView.swift:370`), carte d'embarquement, import de pass, aéroports. Texte « Terminé » sur sept feuilles qui n'éditent rien (note de frais, année en revue, poster, règles de voyage, journal, Bon à savoir, Réglages). Correctif : toutes les feuilles de consultation sur `SheetHeader(.modal(leading: .close))`, « Terminé » réservé à l'enregistrement.

**F11. Casse incohérente.** « Sign in » dans `SettingsView.swift:497, 506` contre « Sign In » ailleurs. Correctif : « Sign In » partout.

### Système

**F8. Rien n'impose les contrôles.** Pas de dossier `.github/` : ni `Scripts/check-strings.py` ni `RefinedSnapshotTests` ne tournent en CI. Les 12 chaînes non traduites (F5) le montrent. Correctif : un workflow macOS qui lance les deux.

**F9. Les tokens existent mais servent peu.**

| Mesure | Tout FlightKit | Ajouté depuis `041ffdc` |
|---|---|---|
| `themeFont` | 64 | 10 |
| `scaledFont(n)` littéral | 773 (39 tailles) | 45 |
| `cornerRadius:` littéral / token | 101 (27 valeurs) / 31 | 10 / n.m. |
| Paddings littéraux | 938 (38 valeurs) | n.m. |
| Hex hors `Theme` | 34 | 8 |

Le paywall et la connexion, tout neufs, ajoutent ombres brutes, hex, rayons 14 et 26. Correctif : migrer ces deux écrans d'abord, puis une règle de lint sur `cornerRadius: [0-9]` et `0x`.

## P2, adaptation

**X2. Couleurs de retard brutes sur du texte.** Ambre `Theme.late` (2,35:1) dans `CalendarSettingsView.swift:94, 109`, `FriendsView.swift:121`, `EstimatedProgress.swift:49`, `BoardingPassView.swift:197`. `Theme.veryLate` et `Theme.onTime` dans `SignInView.swift:158, 198`, `DetailTiles.swift:74`, `ProfileRows.swift:43`, `SettingsView.swift:723` et quatre autres. La correction A3 ne couvrait que `StatusLine` et `BoardRow`. Correctif : jetons `*Text`, plus une règle de lint.

**X3. Blanc sur accent sous le seuil, sans variante fort contraste.** `Theme.swift:37`. Bouton Ajouter (14 pt), bouton d'achat du paywall, badge « Économise x % » (12 pt) : 4,02:1 en clair, environ 3,7:1 en sombre, inchangé avec Augmenter le contraste. Correctif : un jeton de remplissage accent plus foncé (par exemple #0066D6) avec variantes fort contraste.

**X4. Rang « Temps perdu par compagnie » tronqué en grandes polices.** `Passport/DelayReportParts.swift:215-239, 255`. Trois éléments sur une ligne, `lineLimit(1)` : « Air Fr… 3 of… » en AX3. Libellé VoiceOver en `String` anglaise, « 3h 00m » en dur. Correctif : pile verticale en AX, clé de catalogue, `Duration.formatted`.

**X5. Pastille d'action à largeur figée qui écrase le message en AX5.** `ErrorBanner.swift:48-63, 178`, `PaywallView.swift:455-466`. Le message tombe à un mot par ligne. Correctif : `ViewThatFits` qui passe la pastille sous le texte.

**X6 (F12). Carte de plan du paywall : nom et badge côte à côte.** `PaywallView.swift:398-417`. En AX5 et en français (« Gratuit pendant 1 semaine »), le nom se coupe ou le badge déborde. Correctif : pile verticale en AX.

**X7. Zone d'achat épinglée hors du défilement (non vérifié).** `PaywallView.swift:93-95, 227-251`. En AX5 ou en paysage, la partie défilante peut presque disparaître. Correctif : en AX, seul le bouton reste épinglé.

**X8. Titres des feuilles tronqués.** `SheetHeader.swift:118-123` : `lineLimit(1)` et 88 pt de marge de chaque côté. « Travel doc… » en AX5. Correctif : deux lignes et `minimumScaleFactor` en AX.

**X9. Bandeau « partage en pause » coupé en AX.** `FriendsView.swift:119-123`, en ambre en plus (X2).

**X10. iPhone en paysage sans mise en page (non vérifié).** `project.yml:66-71` ne déclare d'orientations que pour l'iPad. L'iPhone tourne, et la feuille, la pastille et les onglets tiennent dans environ 390 pt de haut. Correctif : bloquer l'iPhone en portrait, ou concevoir le paysage.

**F5. 12 chaînes absentes du catalogue** (`check-strings.py`), toutes ajoutées depuis `041ffdc` : `DelayReportParts.swift:201, 219, 245, 247`, `PassportSections.swift:276, 307, 308`, `DelayChart.swift:69`, `DelayTrendChart.swift:165-167`, `SignInView.swift:207` (« Password »). C'est une rechute de A2.

**F6. Textes impossibles à traduire, invisibles pour le script.** `Text(ui:)` cherche la chaîne déjà interpolée : `DelayChart.swift:150, 188, 189`, `AircraftStatsView.swift:226`, `SearchStartSection.swift:133`. Résumés VoiceOver en `String` anglaise, dont `DelayChart.swift:215-225` qui force `Locale("en_US")`. Correctif : clés à format avec `String(localized:)`, et le script étendu à `Text(ui: "…\(`.

**F7. VoiceOver lit l'erreur en anglais.** `Passport/PastFlightEditor.swift:327, 488` : « Erreur : This flight could not be saved. » Correctif : `UIText.localized(error)`.

**F10. Catalogue de composants incomplet.** Paywall absent de `ComponentGallery` et des snapshots (`PlanCard`, `PrimaryPurchaseButton`, `ProOwnedCard`), comme l'`ErrorBanner` en limite de plan. Snapshots en anglais seulement. Six fichiers de `Refined/` sans bloc `// Contract`. Correctif : spécimens du paywall dans tous ses états, plus une variante française à `.accessibility3`.

**S13. Un suivi qui échoue après la fermeture de la recherche ne dit rien.** `UI/Screens/SearchView.swift:419-432`. Le succès passe par le toast « Ajouté », l'échec reste dans la bannière de la recherche fermée. Correctif : toast d'erreur avec Réessayer.

**B14. Cibles sous 44 pt.** Partager du Passeport (34 pt, `PassportSections.swift:36`), puces « Vols par » (34 pt, `:196`), puces de tri (32 pt, `PassportCards.swift:317`), Partager du rapport de retards (36 pt, `DelayReportParts.swift:352`). Correctif : `.minTapTarget()`.

**B17. Barre Terminé du clavier hors NavigationStack (non vérifié sur appareil).** `TravelDocumentsView.swift:420` (pavé numérique du Redress), `SuggestFeatureSheet.swift:36`. Si elle n'apparaît pas, le pavé numérique n'a pas de touche Terminé.

## P3, signature

- **B18.** Haptique en double : glissement complet (`Shared/SwipeToDelete.swift:49`) puis toast « Retiré » (`MyFlightRow.swift:446`).
- **B19.** Nom d'objectif sans majuscules aux mots (`PassportTools.swift:52`), `ProfileRows.swift:20` sans `textContentType(.name)`, échec d'ajout de photos au journal sans Réessayer (`TravelJournalCard.swift:53`).
- **X11.** Certaines annonces de toasts restent en anglais : `showToast` annonce le texte brut (`HomeModel.swift:775`, `:949`, `PassportView.swift:90`).
- **X12.** Montre : « \(n) percent flown » non traduit (`WatchFlightScreen.swift:138`).
- **X13.** Verre : pastille d'onglets et cercle Recherche sans `GlassEffectContainer` commun (`ShellChrome.swift:201, 213`). Verre sur des pastilles d'information (`StatusLine.swift:86`, `OfflineBanner.swift:114`). `ConfirmButton` sans grand aperçu ni chargement annoncé.
- **X14.** Le zoom de la ligne vers la carte est du code mort (`CardStack.swift:73-75`, `CardZoom.swift:25, 132`) : toute carte monte du bas. Rebrancher (en fondu sous Réduire les animations) ou supprimer.
- **X15.** Smart Invert non géré : globe, rendus d'avions, logos et ciel seront inversés. Ajouter `accessibilityIgnoresInvertColors`.
- **X16.** Paywall : « Chargement des prix » lu trois fois par VoiceOver (`PaywallView.swift:160-163`).
- **F13.** « %@ tous les %@ » donnerait « tous les 2 semaines ». Aucun produit actuel n'a de période supérieure à 1.

## Ce que l'app fait déjà très bien

- **My Flights** : la copie enregistrée s'affiche d'abord, un rafraîchissement raté ne l'efface jamais, pastille hors ligne avec âge, rechargement au retour du réseau et au premier plan.
- **Annuler** : le serveur n'est prévenu qu'après la fenêtre, donc code de réservation, siège et notes sont gardés. Pas de double envoi.
- **Serveur** : suivre et ne plus suivre se répètent sans risque. Un suivi dont les alertes échouent est annulé, donc Réessayer marche.
- **Paywall et règle 3.1.2** : prix de StoreKit seulement, essai seulement si éligible, renouvellement et préavis de 24 h écrits, Restaurer, conditions et confidentialité à 44 pt, Gérer l'abonnement, états complets (Ask to Buy, Temps d'écran, pays non servi, période de grâce), tout en français au tutoiement, tests `ProPurchaseTests`.
- **Composants partagés** en place et utilisés : `guardsUnsavedChanges`, `confirmDestructive`, `LoadingButtonStyle`, `minTapTarget`, `FormField`, `keyboardDoneBar`, `failureAlert`, vocabulaire `Haptics` sobre.
- **Réduire les animations** suivi dans tout le code neuf : morph Ajouter, toasts, onglets, achat réussi, splash, ciel, globe.
- **Pastille d'onglets** : contour au repos, plein pour l'onglet choisi, transition de symbole, tic seulement au changement.
- **Live Activity, widgets et Montre** regroupés pour VoiceOver avec résumés parlés.
- **Formulaires modèles** : Suggérer une fonction, Travel Documents, Profil.
- **Catalogue** : 1790 clés, toutes traduites en français hors F5, tutoiement cohérent.

## Corrections du 18 novembre : ce qui tient

| Famille | Tiennent | Rechutes ou partiels |
|---|---|---|
| États (E) | E1, E3 à E7, E9 à E11, E13, E15 à E17 | E8 (S10), E12 (S9) ; E2 partiel (S8), E14 partiel (push Live Activity sans `staleDate`, `supabase/functions/push-sender/handler.ts:692-703`) |
| Interactions (I) | I1, I3 à I7, I9 à I16 | Motifs repris sur du code neuf : I1 (B2, B6), I2 (B3), I8 (B4, B9, B14), I14 (B5), I5 et I12 non généralisés (B13) |
| Accessibilité (A) | A5 à A8, A10 | A3 et A4 partiels (X2, X3) ; A11 et A12 rechutent sur le code neuf (X4, X5, X12) ; A2 rechute (F5) ; A1 partiel (phrases météo du cœur Rust et NOTAM en anglais) |
| Fondations (D) | D1, D3, D5, D6 | D2 partiel (F7) ; D7 à D9 : tokens posés sans migration (F9) ; D10 partiel (F10) |

## Ordre de correction proposé

1. **Avant la soumission avec achat intégré (FL-30)** : S3, S4, F4, B1. Le relecteur Apple passe par la connexion par mot de passe et le paywall.
2. **Système de toasts, en une fois** : S1, S2, B10, X1, S7, B11, S6, B12, X11. Un seul composant, beaucoup de constats.
3. **Hors ligne cohérent** : S8, S9, S10, S11, S5, S13.
4. **Formulaires et boutons** : B2, B3, B4 à B9, B13, B14, F3, F11.
5. **CI** : F8, puis F5, F6, F7, F10 (le script et les snapshots empêchent les rechutes).
6. **Adaptation** : X2 à X10, F9 sur le paywall et la connexion.
7. **Signature** : P3.

Reste à faire pour cette revue : la passe visuelle sur simulateur (clair, sombre, français, AX5, contraste augmenté), qui confirmera X4 à X10, F12 et B17.
