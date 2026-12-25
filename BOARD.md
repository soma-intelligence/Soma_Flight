# Board
<!-- board v1 prefix:FL next:50 -->

## Roadmap

## Doing
- FL-1 P1 Soumission App Store de la build 2026112501 `since:2026-11-25`
  Reste : Build 202612232251 envoyée à App Store Connect le 2026-12-23, pas soumise. Première version gratuite, Apple seul, sans Pro (docs/app-store-checklist.md, First release). Refus Apple du 2026-11-27 : règle 2.1, informations demandées ; réponse prête dans listing.md, à approuver par Quentin. Reste (Quentin) : contrat Apple, pages privacy et support, source de vol payante puis déploiement, clé APNs, archive des comptes supprimés, droits des images, note du fondateur, vidéo sur iPhone, iPad oui ou non. Reste (moi, ensuite) : captures refaites avec les heures d'arrivée, fiche poussée, build attachée, envoi en validation.
- FL-2 P2 Version web (Apps/Web) : premier jet à finir `since:2026-11-11`
  Reste : Commits poussés sur main, rien déployé. Vérifier la connexion email réelle, le décodage du 503 de flight-lookup, les tests Deno des fonctions enveloppées.
- FL-29 P2 Live Activity + Dynamic Island redesign (carte du trajet, progression sur le bord) `since:2026-12-02`
  Reste : Commité 61f66e49. Reste : test sur iPhone physique (hauteur de l'île), champs ceinture bagages et embarquement côté push-sender.
- FL-31 P1 Revue premium complète de l'app (checklist, 2026-12-06) `since:2026-12-06`
  Reste : Corrigés et commités : S3, B1, F4, S4 (S14 S15 S16), F14, B20, X17, P-05, P-01 (0a4a2d41), S1 S2 B2 (8ad4b71d, FL-33). Tout est dans la build 202612112300. Restent : P-02 (grâce + URL notifications dans ASC), P-03, P-04, P-06, P-07 ; listing.md à pousser vers ASC ; passe visuelle simulateur
- FL-32 P1 Onboarding v2 + Live Activity animée (maquette motion-onboarding/flight validée) `since:2026-12-08`
  Reste : Quentin réécrit la note du fondateur (DRAFT dans FounderPostcard.swift); essai sur un vrai iPhone (simulateur iPhone absent, testé sur iPhone Duo fermé)
- FL-34 P2 Réglages minimalistes : icônes dans une page, export en un menu `since:2026-12-11`
  Reste : Commité 1d9325cf. Reste : essai sur simulateur (Pro, Documents, Calendrier visibles).
- FL-35 P2 iPhone Duo plié : onglets en colonne sur le côté `since:2026-12-11`
  Reste : Commité f8e25a74. Reste : vérifier sur le simulateur iPhone Duo plié (colonne visible, touches qui passent).
- FL-36 P2 Exigences de qualité UI : tests sur simulateur et corrections (chargement, hors ligne, saisies, accessibilité) `since:2026-12-21`
  Reste : Essai sur un vrai iPhone.
- FL-38 P2 Vitesse de tout le système : lancement, globe, web, backend `since:2026-12-22`
  Reste : airport-board (v17), flight-lookup (v14) et flight-position (v14) déployées le 2026-12-22 depuis bc48b12c, démarrage vérifié, pas essayées avec un compte connecté. Les autres fonctions qui embarquent flightcore gardent l'ancien paquet WASM, sans effet. Reste : mesurer le lancement sur un vrai iPhone (QualityLabUITests/testColdLaunchTime).
- FL-39 P2 Passport comme la vidéo de référence : passeport de l'année, partage, lampe UV `since:2026-12-22`
  Reste : Livré et poussé, 9d545f4b. L'étagère de carnets a été refusée par Quentin, ne pas la remettre. Reste : essai sur un vrai iPhone (fluidité, Message), bouton Instagram si Quentin fournit un identifiant d'app Meta.
- FL-40 P2 Clavier, textes et animation d'entrée `since:2026-12-22`
  Reste : Tout est poussé et installé sur l'iPhone 18 Pro Max de Quentin (version 202612222107). Essai par Quentin : lancement, toucher pour passer, Réduire les animations, clavier à l'écran, textes français. Sortie du jet toujours jouée (1c5df549) : l'accueil ne la couvre plus.
- FL-41 P2 Passeport complet : pays, temps, avions, retards, photos, film et PDF `since:2026-12-22`
  Reste : Pages pays, temps, avions, retards et photos, menu des années, partage par page, film et PDF faits, testés et poussés, 08895b32. Installé sur l'iPhone 18 Pro Max de Quentin (version 202612222109). Raccourci Siri fait, lien testé, phrase jamais dite à Siri. Reste : essai par Quentin sur ce vrai iPhone (durée du film, Message, Siri).
- FL-43 P2 Sources de vol gratuites enchaînées (test non commercial) `since:2026-12-22`
  Reste : Chaîne licensed prête et testée (docs/free-providers.md), pas déployée : elle attend l'achat d'un forfait (conseil : AeroDataBox Pro, 7,50 $ par mois) et le oui de Quentin. Poussé et déployé le 2026-12-23 : maintenance, follow-flight, flight-lookup, flight-position, airport-stats, airport-board, avec STATUS/BOARD/POSITION_PROVIDER=free et FREE_SOURCES_NONCOMMERCIAL=true. Le poll répond provider free. Retour arrière : aviationstack, aviationstack, opensky. Reste : essai avec un compte connecté, clé AeroDataBox gratuite (Quentin) puis une vraie réponse à la place des fixtures aerodatabox_*_built.json (Aviationstack à 95/100 en décembre), mention Avinor ajoutée aux listes, widgets et Watch (écrans Watch pas regardés), encore absente des widgets rond, coin et en ligne, du centre de contrôle, des Live Activities et des pages partagées, offre payante et retrait de FREE_SOURCES_NONCOMMERCIAL avant la sortie publique.
- FL-44 P2 Audit d'accessibilité Apple : trier les 4 rapports (contraste, textes coupés) `since:2026-12-23`
  Reste : Audit relancé le 2026-12-24 : les 4 tests vont au bout et échouent encore (sombre 73 alertes, clair 111, grand texte 8, français 26). Corrigés et vus à l'écran (bff9e81d) : 17 lignes françaises manquantes, durée du vol à 4,67:1, « Cancel » de la recherche à 4,86:1, « Kilometers » sur une ligne en grand texte (l'audit le signale encore, le mot s'affiche en entier). Fausses alertes vérifiées : avatar, textes sous la barre d'onglets, éléments hors écran, bande de balayage. Reste : « Added » à 3,83:1 (bouton inactif), décider si le test ignore les fausses alertes, étiquettes VoiceOver du rapport de retard encore en anglais sur un iPhone français, script check-strings qui ne voit pas %@ mis pour %lld.
- FL-42 P2 Couche météo des précipitations sur le globe (à la place de la 3D) `since:2026-12-22`
  Reste : Poussée et installée sur l'iPhone 18 Pro Max de Quentin (version 202612222107). Reste : fluidité du globe avec la pluie sur ce téléphone, vue iPad et Duo, message en cas d'échec réseau. Pas de bouton sur Mac ni sur le web. Source : Environment Canada (prévision mondiale, sans clé, usage commercial permis). RainViewer écarté (usage personnel seulement). Mention Environment Canada vérifiée le 2026-12-23, lien vers la licence ajouté. Tour de contrôle dans sa propre bulle (ce98accc).
- FL-49 P2 Cartes du Passport plus fournies (passeport, retards, avion) `since:2026-12-25`
  Reste : Spec validée. Plan écrit (docs/superpowers/plans/2026-12-25-richer-passport-cards.md), à relire par Quentin. Ensuite code.

## Blocked
- FL-7 P1 Clé APNs et mise en prod des notifications
  Bloqué : fournir la clé APNs et l'URL de redirection somaflight://auth-callback dans le tableau Supabase, puis valider le test push et Live Activity sur appareil réel.
- FL-8 P2 Licences logos et vues de profil des avions
  Bloqué : choisir le fournisseur (Airhex pour les logos, Logostream ou Airliners Illustrated pour les profils), signer, et trancher la question marque déposée avec un juriste. Les images IA montrent des marques de compagnies.
- FL-9 P2 Clé MapKit JS pour la version web
  Bloqué : créer la clé MapKit JS, valider le projet Vercel, le DNS flight.somalabs.me et le oui pour déployer les fonctions avec CORS et mapkit-token.
- FL-27 P1 SMTP Supabase prod pour les liens de connexion email `since:2026-12-01`
  Sans SMTP configuré, Supabase n'envoie les liens de connexion qu'aux membres de l'org. Bloque la connexion par email pour les testeurs et la review.
  Bloqué : choisir un fournisseur d'emails (Resend conseillé, gratuit jusqu'à 3000 mails par mois), créer le compte, vérifier le domaine somalabs.me (DNS), puis me donner la clé SMTP. Aucun projet Supabase n'a de SMTP aujourd'hui.
  Reste : Lien par email masqué en Release pour la 1.0 (EMAIL_SIGN_IN_ENABLED = NO) : SMTP ne bloque plus la première sortie.
- FL-3 P0 Accord développeur Apple et profils de provisioning `since:2026-12-12`
  Question : le titulaire du compte (Chloé) accepte le Program License Agreement, puis création des App IDs me.somalabs.flight et .widgets (Sign in with Apple, push, App Group) et des profils iOS et Mac.
  Réponse : Décide toi-même : prends l'option la plus prudente et réversible, explique ton choix dans le commit.
  Bloqué : aucune commande de test ; commits sur la branche nightboard/FL-3-20261212
- FL-6 P0 Clé AeroAPI Standard et conditions B2C `since:2026-12-12`
  Question : lire les conditions commerciales, souscrire le niveau Standard, poser AEROAPI_KEY dans Supabase, puis dire quand basculer SCHEDULES_ENABLED et BOARD_PROVIDER. Sans clé, horaires et prévisions restent sur fausses données.
  Réponse : Décide toi-même : prends l'option la plus prudente et réversible, explique ton choix dans le commit.
  Bloqué : Souscrire AeroAPI Standard (100 $ par mois minimum) ou commencer avec AeroDataBox Pro (7,50 $) ? Conseil : AeroDataBox pour la 1.0. Prix de la recherche par route corrigé (0,05).
- FL-30 P2 Règles app premium (vidéo 8 règles) `since:2026-12-06`
  Bloqué : signer le Paid Apps Agreement dans App Store Connect (entité légale, banque, fiscalité). Sans lui, pas d'achat Pro, même en sandbox.
  Reste : État ASC vérifié le 2026-12-12 : groupe Soma Flight Pro, monthly 3,99, annual 34,99 avec essai 1 semaine, lifetime 149,99 créés avec traductions EN/FR, captures de review, 175 pays ; période de grâce 16 jours (prod et sandbox) ; URL notifications v2 en prod et sandbox. Les 3 produits restent en Missing Metadata car l'accord Paid Apps n'est pas signé (seul Free Apps est en vigueur). Reste : Quentin met à jour l'entité légale (Business > Edit Legal Entity), signe le Paid Apps Agreement, remplit banque et fiscalité ; puis attacher les 3 produits à la version 1.0 avant de soumettre. Issuer ID du compte : c683b295-0dd1-44d5-a125-3f3e4db43c12 (la clé 8SF7458LGH n'a que le rôle Developer). Pro coupé en Release pour la 1.0 (PRO_ENABLED = NO) : cet accord ne bloque plus la première sortie.

## Todo
- FL-10 P1 Vérifications sur appareil réel
  Pushs APNs, Live Activity, tap de notification à froid, Keychain en sandbox Mac, Sign in with Apple, export et suppression de compte, build -StoreDemo sur la Watch.
- FL-12 P2 Migration airlines 20261104000010 absente du cloud
  Vérifier le delta de lignes (39 compagnies) sur le projet Flight, compter avant et après le push.
- FL-13 P2 Asiana : passer en SkyTeam après le 2026-12-16
  Mettre à jour supabase/seed/airlines.csv, régénérer la seed et le JSON de l'app, ajouter une migration delta.
- FL-14 P2 Rustines d'audit premium restantes
  E14 (pushs backend sans date de péremption), phrases NOTAM et météo Rust encore en anglais, verre absent des snapshots macOS.
- FL-15 P2 Couche proactive : connexion en danger et heure de départ
  Croiser retard entrant, temps de correspondance minimum et distance entre portes ; calcul de "leave now" avec trajet MapKit et attente sécurité.
- FL-28 P2 Connexion Google : fournisseur absent en prod, bouton masqué en Release `since:2026-12-01`
  Fournisseur pas activé dans Supabase prod. Décider : l'activer ou garder le bouton masqué. Google retiré des notes de review.

## Later
- FL-16 P3 Plan de jet lag avec Prism
  Moteur Circadian partagé via WellnessKit, calcul sur le téléphone. Spec 2026-11-08-prism-integration.
- FL-17 P3 Droits des passagers EU261 et DOT
- FL-18 P3 Serveur MCP personnel pour les données de vol
  Question ouverte : pour le propriétaire seulement ou pour tous les utilisateurs.
- FL-47 P3 Nom de ville des aéroports partout (Milan au lieu de Ferno), comme dans la recherche

## Done
- FL-33 P0 Correctifs P0 S1, S2, B2 (suppression Passeport, Annuler après arrière-plan, objectif de statut) `since:2026-12-11` `done:2026-12-23`
- FL-45 P2 Tests Swift qui expirent sous charge du simulateur `since:2026-12-22` `done:2026-12-23`
- FL-48 P1 Avion dessiné supprimé partout, photos à la place `since:2026-12-23` `done:2026-12-23`
- FL-46 P1 Recherche : comprendre tout ce qu'on tape, réponse immédiate `since:2026-12-23` `done:2026-12-23`
- FL-37 P2 Revue design utilisateur (Claude et Astra), texte minimal et vitesse `since:2026-12-21` `done:2026-12-22`
- FL-11 P1 Compte démo pour la review Apple `since:2026-11-27` `done:2026-12-12`
  Compte email avec quelques vols suivis, à mettre dans les notes de review.
- FL-4 P1 Pages vie privée et support en 404 `done:2026-12-11`
  Question : débloquer le déploiement Vercel de somalabs.me (Git deploys bloqués), puis fusionner les PR landing /legal/soma-flight-privacy et /support. Les deux URLs sont obligatoires dans App Store Connect.
  Réponse : Décide toi-même : prends l'option la plus prudente et réversible, explique ton choix dans le commit.
- FL-5 P1 Révocation du jeton Apple à la suppression de compte `done:2026-11-30`
- FL-26 P2 Icône principale : jet blanc sur fond sombre `since:2026-11-30` `done:2026-11-30`
- FL-25 P0 Contrôle Nightboard de bout en bout `since:2026-11-27` `done:2026-11-27`
  Précision : Test du workflow Nightboard. Étape 1 : ouvre la pièce jointe avec Read, puis passe cette carte en Blocked avec une ligne Bloqué : qui demande si l'onglet visible sur la capture s'appelle bien À toi (propose oui ou non), commite BOARD.md et arrête-toi. Étape 2, seulement si une ligne Réponse : existe : déplace la carte en Done. Ne modifie aucun autre fichier que BOARD.md.
  Pièce jointe : ios-inbox.png
  Question : l'onglet visible sur la capture ios-inbox.png s'appelle-t-il bien À toi ? Réponds oui ou non (la capture montre l'onglet À toi sélectionné, titre À toi).
  Réponse : oui
- FL-19 P1 Écran de lancement animé et splash avion `done:2026-11-18` `3d7ccb34`
- FL-20 P1 Audit premium iOS : 59 points corrigés `done:2026-11-18` `c6bea3ff`
- FL-21 P1 Refonte Flight refined depuis Penpot `done:2026-11-17` `4d5bcf48`
- FL-22 P2 Bouton Suggérer une fonctionnalité dans Réglages `done:2026-11-23` `c2629174`
- FL-23 P2 Aéroports par code ICAO, 14 types d'avion, vue de profil pour chaque type `done:2026-11-25` `c3db81e3`
- FL-24 P2 Argument de lancement -StoreDemo pour les captures `done:2026-11-26` `5fc56401`
