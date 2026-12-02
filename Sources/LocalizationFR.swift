/// Перевод интерфейса на французский. Строка номер N соответствует ключу номер N в `buroKeys`.
let translationsFR: [String:String] = buroTranslations(#"""
Confirmation requise
Demandes : %d
Le mode de l’exécution en cours est « %@ ».
Le mode « %@ » prendra effet à la prochaine exécution. L’arrêt renvoie la consigne au brouillon.
Refuser
Autoriser jusqu’à la fin de l’exécution
Autoriser une fois
À la demande
Confirmer à ma place
Interdire les demandes
Lecture seule
Dossier de travail
Écriture parallèle par fichiers
Accès complet
Choisis un fichier d’agent .
. Les fichiers portant l’ancienne extension .buroagent sont lus aussi.
Ouvrir
Le fichier contient tous les réglages de l’agent, y compris tes consignes et les textes des prompts. Ne le transmets qu’à des personnes de confiance.
Exporter
Importer un agent
L’agent rejoindra le catalogue et le projet « %@ ». Aucune exécution n’est lancée.
Annuler
Ajouter un agent
Intervenant
Nom de l’intervenant
Domaine
Par exemple, développement
Couleur du profil
Couleur du bloc #%06X
 · Fichier de la version 
Travail de Codex et Claude
Moteur par défaut
Le fichier n’indique pas de mode : « %@ » s’applique.
Nombre maximal de tours : %d
Intervenant en mode avec relecteur : 
Modèles et confirmations
Effort : 
Auto
modèle non vérifié
Confirmations : 
 · dans le fichier « %@ »
Accepter « %@ » depuis le fichier
Sans ce choix, la confirmation automatique est remplacée par « %@ ». L’interdiction des demandes est reprise telle quelle.
Remplacements effectués à la lecture du fichier
Consignes et prompts
Les textes sont affichés mot pour mot, les variables comme {{history}} ne sont pas substituées.
personnalisé
par défaut
Le modèle de texte définit la mission reçue par la CLI. Lis-le en entier.
Profil : assistance
Profil : développement
Profil : marketing
Profil : personnalisé
La limite de %@ est épuisée.
Impossible d’ouvrir l’image
Agent
Fichier illisible : un objet JSON au format « %@ » est attendu.
Le fichier n’a pas de champ format.
Le fichier a un autre format : format = « %@ », « %@ » est requis.
Le fichier n’a pas de champ version.
La version de format %d n’est pas prise en charge : l’application lit la version %d.
Le fichier n’a pas d’objet agent.
Le champ agent.name est obligatoire et ne peut pas être vide.
Le champ agent.agent est obligatoire et ne peut pas être vide.
Le champ agent.kind est obligatoire.
Valeur non admise dans agent.kind : « %@ ». Disponibles : 
Le champ agent.prompts.%@ doit être une chaîne.
La clé prompts.rules est ignorée : les consignes de l’agent passent par le champ rules.
La clé de prompt « %@ » est ignorée : l’application ne la connaît pas.
Le portrait « %@ » est inconnu : la mise en forme par type de rôle est conservée.
Le champ agent.tileRGB est hors de la plage 0…16777215 : %d.
Moteur non admis dans agent.modelDefaults : « %@ ». Disponibles : 
Le champ agent.modelDefaults.%@ doit être un objet.
Le champ agent.modelDefaults.%@.model ne peut pas être vide.
Valeur non admise dans agent.modelDefaults.%@.effort : « %@ ».
Valeur non admise dans agent.team : « %@ ». Disponibles : 
Le champ agent.rounds est hors de la plage %d…%d : %d.
Moteur non admis dans agent.approvalPolicies : « %@ ». Disponibles : 
Valeur non admise dans agent.approvalPolicies.%@. Disponibles : 
Confirmations de %@ : « %@ » dans le fichier → « %@ ».
Le champ agent.%@ est ignoré : l’application ne le connaît pas.
Le fichier d’agent dépasse %d Kio (%d octets) et n’est pas lu.
Le champ %@ doit être une chaîne.
Valeur non admise dans %@ : « %@ ». Disponibles : 
Le champ %@ doit être un nombre entier.
Le champ %@ doit être un objet.
Le modèle %@ « %@ » n’est pas vérifié : le catalogue des modèles est indisponible.
Le modèle %@ « %@ » est indisponible : « Par défaut CLI » a été choisi.
L’effort %@ « %@ » est indisponible pour le modèle choisi : réinitialisé sur « Auto ».
Installe la CLI %@, puis relance l’exécution.
Une connexion via ChatGPT est requise. Ouvre Terminal et exécute codex login.
Une connexion avec l’abonnement Claude est requise. Ouvre Terminal et exécute claude auth login.
La limite de Claude Code est épuisée.
Claude Code s’est arrêté sur une erreur.
Outil · 
Prépare le résultat
Session Claude Code ouverte
Codex s’est arrêté sur une erreur.
Exécute une commande
Modifie des fichiers
Travaille sur la tâche
Session Codex ouverte
Claude Code n’a pas activé « Confirmer à ma place ». Vérifie que Auto est disponible pour le modèle et le compte choisis.
Claude Code n’a pas confirmé le mode automatique.
Claude Code a demandé une nouvelle connexion. Appuie sur « Se connecter à Claude Code » dans le menu du tableau ou dans la fiche, puis répète la consigne.
%@ s’est terminé sans résultat (code %d).
Document
Image
Terminer les exécutions actives ?
Des intervenants travaillent encore dans AI - Command Center.
Continuer le travail
Arrêter et quitter
Nouvelle tâche
Ajouter un projet…
Coordinateur…
Historique des versions
Toi
Moi
Écris la première consigne pour cette tâche.
Vers les derniers messages
Énoncé
Travail avec l’agent
Relecteur
Comme l’agent
Ajoute au projet un agent à qui la tâche peut être transmise.
Titre de la tâche
Enregistrer
Renommer
Transmettre
Étape
Ouvrir dans le Finder
Étape de la tâche
Tâches liées · 
Section de la fiche
Marquer comme consulté
Lire à voix haute / arrêter
Vers la base de connaissances
Le résultat de l’intervenant apparaîtra ici.
Pas encore d’exécutions.
Temps consacré à cette entrée
Texte de la requête
L’agent attend une réponse à sa question dans le chat
Modèle
Modèles
Réglages de l’exécution
Intervenant de secours
En cas de scores égaux ou sans données pour les deux services.
Intervenant de la tâche
Mode d’exécution
Nombre maximal de tours : 
Pièces jointes en cours…
Se connecter à Claude Code
Arrêter
Lancer la tâche
Réaliser la tâche
Analyser la tâche
Répondre
Envoyer
Dans la file de messages de cette tâche
Envoyer la consigne
Consigne pour le domaine « %@ »
Valider
Indique la règle et les conditions dans lesquelles elle s’applique à d’autres tâches.
Accès · 
Accès
Le dossier de travail lance l’intervenant dès que le dossier est libre. L’écriture parallèle planifie d’abord les fichiers précis. L’accès complet autorise des commandes avec les droits de l’utilisateur actuel.
Confirmations de la prochaine exécution
Confirmations
Comme l’agent · 
Politique de confirmation pour la prochaine exécution manuelle dans ce chat.
Sera conservée pour une exécution manuelle d’un seul intervenant, le choix automatique ou l’exécution avant relecture.
L’agent n’a renvoyé ni cahier des charges finalisé ni question à son sujet. Tu peux répéter la consigne.
Impossible d’enregistrer la transmission.
Choisis un autre agent du projet et indique la consigne.
Attends la fin de l’exécution en cours dans la fiche.
De 
Transmettre la tâche
À qui
Choisis un agent
Consigne
Transmettre et lancer
Sans renfort
Minimal
Faible
Moyen
Élevé
Très élevé
Maximal
Ultra
Par défaut CLI
Renfort
Ultra · avec délégation
Niveau de raisonnement pour %@
Renfort %@
Par défaut
Autre modèle…
Modèle pour %@
Modèle %@
Identifiant du modèle
Appliquer
Saisis l’identifiant d’un modèle disponible dans ta CLI.
Session
Semaine
Réinitialisation 
Impossible d’ouvrir le canal de communication avec l’agent.
App Server a rejeté la requête de Codex.
App Server n’a pas ouvert la session Codex.
Codex n’a pas appliqué le mode de confirmation choisi. Vérifie les restrictions dans les réglages de Codex.
Codex n’a pas confirmé les limites exactes d’écriture avant de commencer.
Codex n’a pas appliqué le niveau d’accès choisi. Vérifie les restrictions dans les réglages de Codex.
La session Codex a été interrompue avant la réponse.
L’agent a renvoyé une réponse vide.
Dossier  
Accès au réseau
Saisie dans le terminal
Exécution d’une commande
Modification de fichiers
Dossier demandé pour l’écriture  
Droits supplémentaires
App Server s’est terminé avant la réponse.
Impossible de connecter le micro d’entrée. Vérifie les réglages du son de macOS.
Le registre n’a pas de lien valide vers le chat Codex
L’historique des exécutions Codex est momentanément indisponible
L’historique Codex n’a aucune trace de cette exécution
Codex n’a pas confirmé la fin de l’exécution
L’historique Codex ne contient pas d’heure de fin valide
Coordinateur
Vérification %@
Revérifier
Fermer
Projet
Tous les projets
Section
Tâches en cours
Journal des libérations
Arrêter l’exécution ?
« %@ ». La consigne sera enregistrée dans le brouillon, l’écriture sera libérée après l’arrêt du processus.
Vérification des exécutions et des attributions…
Aucune exécution ni blocage
En attente de lancement
En cours
Attendent une réponse
Processus des exécutions précédentes
Groupe de processus %d
On attend la fin du processus qui retient encore l’écriture.
Statut non confirmé
La fiche est en file sans exécution planifiée
Arrêt en cours…
Retirer de la file
Arrêter…
Heure de lancement
Temps d’attente
Actif
Peut être libéré
Écriture dans le Finder
Retirer l’attribution
Vérifié %@
Ressources d’écriture (%d)
Aucune attribution libérée pour l’instant
Reprise %@
Attendent l’écriture · 
Des tâches sont en cours
Des résultats n’ont pas été consultés
Tâches internes · 
Tri des tickets · 
 · n° 
En relecture
Tableau des tâches
Ajouter un projet
Choisis une tâche sur le tableau
Sa conversation s’ouvrira ici.
L’agent a été ajouté au projet « %@ ».
Compris
Statistiques
Statistiques du projet
PROJETS
Choisir un projet
DANS LE PROJET
Toutes les tâches
AGENTS
Pas encore d’agents
Dossier du projet
Dans le projet actuel
Fais glisser sur le tableau du projet actuel
Réglages de l’agent…
Ajouter au projet actuel
Exporter…
Dossier du projet dans le Finder
Projets et filtres du tableau
Agents : %d   /   Tâches : %d
Attendent une réponse %d
Réglages…
Fond du projet…
Afficher la colonne « Terminé »
Replier les colonnes sans tâches
Nouvel espace de travail
Importer un agent…
Ajouter depuis le catalogue
Accès depuis le téléphone…
Se connecter à Claude Code…
Fiches du registre lues : %d
Importer un agent
Importer un agent depuis un fichier .
Réinitialiser le filtre
Trouver une tâche
Import
En attente de tri : %d
Retirer celles en attente
Lecture de l’export…
Attendent une réponse · %d
Aucune tâche marquée
Tâches marquées
Étape de travail de l’agent dans AI - Command Center
Replier la colonne « %@ »
, tâches : %d
, résultats non consultés : %d
. Replier la colonne
Ajouter une tâche
Aucune tâche
. Déplier la colonne
. La colonne est repliée. Déplier
Les réglages de l’agent « %@ · %@ » ont été exportés dans un fichier.
Impossible d’exporter l’agent. 
Le fichier d’agent n’a pas été lu. 
%@ · Tickets lus : %d
 · Hors file de réponse : %d
. Ignorés : %d. %@
Indique l’orthographe correcte du terme.
« %@ » est déjà rattaché à l’orthographe « %@ ».
Le dictionnaire contient déjà %d entrées. Supprime-en une pour en ajouter une autre.
Fichier introuvable
Ouvrir « 
 » dans la visionneuse
Ouvrir 
Ouvrir dans la visionneuse
Afficher dans le Finder
Ouvrir dans une application
Copier le chemin
Retirer 
Impossible d’accepter le fichier.
Fais glisser un fichier depuis le Finder.
Impossible de lire l’image déposée.
Impossible de lire la pièce jointe.
Fais glisser des fichiers ou colle-les dans le texte avec ⌘V
Choisir des fichiers…
Documents
Ouvrir la visionneuse
Parcourir tous les documents de la tâche dans une fenêtre séparée
Pas encore de documents.
 sur 
 (⌥ avec une flèche)
Document précédent
Document suivant
Taille réelle
Ajuster à la fenêtre
Impossible d’afficher « %@ ».
Le fichier « %@ » est introuvable.
Ouvre-le dans une application avec le bouton en haut à droite.
Choisis un fichier : 
L’agent est déjà supprimé.
Fiche introuvable.
Impossible d’enregistrer la fiche.
Nouveau projet
Ajouter
Choisir le dossier du projet…
Nom du projet
Réglages de l’agent
Avatar
Par exemple, assistance
Profil
Assistance
Développement
Marketing
Personnalisé
Couleur du bloc
Confirmations par défaut pour les chats
Modèles par défaut
Réalise le travail
Rédige la relecture
Dès que les conclusions concordent, la réponse finale apparaît dans la fiche.
Connaissances et consignes du propriétaire
Les deux intervenants reçoivent ces consignes au lancement d’une tâche de ce domaine.
Tâche
Nom de la tâche
Retirer de la tâche
Enregistrement…
Créer la tâche
Créer et lancer
Créer la tâche et la confier aussitôt à l’intervenant
Importer
Lien vers l’export d’un ticket ou d’une liste
Choisir un fichier JSON…
Analyser selon les réglages de l’agent
Chaque ticket apparaîtra sur le tableau comme une fiche distincte. Un nouvel import met la conversation à jour.
La dictée dans la langue choisie est actuellement indisponible dans macOS.
Autorise la reconnaissance vocale pour AI - Command Center dans les réglages système.
Choisis un micro d’entrée dans les réglages du son de macOS.
Reste %@
Copier dans le presse-papiers
Copié
Message sur la tâche
Énoncé de la tâche
Le port %d est indisponible.
L’espace de travail n’est pas encore ouvert.
Le port %d est en cours de libération…
Le port %d est occupé ou fermé. 
Accès depuis le téléphone
Mode de connexion
Par internet
Par Wi-Fi
Terminé
Ouvrir le tableau pour le téléphone
QR code avec le lien pour le téléphone
Lien pour le téléphone
Copier
Vérifier sur le Mac
Changer le code d’accès
Les anciens téléphones auront besoin d’un nouveau lien.
Le Mac n’est pas connecté en Wi-Fi ni en Ethernet. Le téléphone a besoin d’une adresse sur le même réseau.
Port
Comment installer sur Android
Le lien ne fonctionne que sur le réseau domestique et seulement avec ce code. À l’intérieur du réseau, les échanges ne sont pas chiffrés : n’ouvre pas le port sur internet.
Connecte le Mac et le téléphone au même réseau Wi-Fi.
Dirige la caméra du téléphone vers le QR code et ouvre le lien dans Chrome.
Dans Chrome, appuie sur « ⋮ » et choisis « Ajouter à l’écran d’accueil » — une icône « AI - Command Center » apparaîtra.
Ouvre les tâches depuis l’icône : le code d’accès est enregistré dans le navigateur, il n’y a pas besoin de scanner à nouveau.
Colle le code d’enregistrement à usage unique du Mac depuis la console du serveur.
Code à usage unique
Enregistrer le Mac
Accès par internet
Le Mac est en ligne
Connexion au serveur…
Déconnecté
Fermer l’accès à ce téléphone ?
Fermer l’accès
Connecter Android
QR code de connexion Android
Ouvre le scanner de QR dans l’application Android. Compare l’empreinte sur le téléphone et sur le Mac, puis confirme le téléphone.
Copier le lien
Connecté
Une nouvelle connexion est nécessaire
Attend une confirmation
L’empreinte correspond
Révoquer
attribution
L’attribution appartient à une autre instance ou à un autre ordinateur
Le processus AI - Command Center est actif · PID %d
Impossible de vérifier le processus · PID %d
Un processus de l’exécution précédente travaille encore
Le processus AI - Command Center et ses exécutions précédentes sont terminés
Une attribution externe requiert la confirmation du propriétaire. Le registre n’indique pas d’exécution
Le registre n’indique pas de chat d’intervenant
Codex confirme une exécution active
L’historique ne confirme pas la fin de l’exécution indiquée dans le registre
L’enregistrement du registre est plus récent que l’exécution terminée dans Codex
s’est terminée
a été interrompue ou s’est terminée sur une erreur
L’historique Codex a confirmé que l’exécution %@
Vif
Moyen
Discret
Image personnelle
Fond standard
Ardoise
Minuit
Graphite
Pinède
Indigo
Basalte
Charbon
Mer
Fumée
Prune
Brume
Glace
Papier
Perle
Menthe
Ciel
Galet
Poudre
Argent
Toile
Sable
Blé
Café
Caramel
Argile
Parchemin
Terre cuite
Kraft
Paille
Cacao
Ce fichier n’a pas pu être ouvert comme image.
Impossible d’enregistrer le fond du projet.
Un fond de tableau personnel permet de voir tout de suite dans quel projet on travaille. Les variantes prêtes sont regroupées par thème d’apparence et l’image personnelle peut être n’importe quel fichier.
Choisir une image…
Remplacer l’image…
Réinitialiser le fond
Saturation
Ajoute d’abord un projet.
Fond du projet
Chaque projet a son fond de tableau : une variante prête pour le thème d’apparence ou une image personnelle.
Configurer le fond…
Remplis la section « 
 ».
Pour transmettre une tâche, conserve {{command}} dans le modèle et {{previous}} dans la transmission de la réponse et de la relecture.
Erreur d’enregistrement
Éditeur de prompts
Vue
Édition
Requête par fiche
Des modifications ne sont pas enregistrées
Enregistré
Enregistrer les prompts
Fermer l’éditeur et abandonner les modifications non enregistrées ?
Abandonner et fermer
Continuer l’édition
Champs de la fiche : {{project}}, {{area}}, {{agent}}, {{rules}}, {{mode}}, {{reference}}, {{title}}, {{detail}}, {{history}}, {{command}}, {{documents}}
Champs de la transmission : {{engine}}, {{author}}, {{previous}}, {{round}}, {{limit}}
Format de réponse de la CLI
Rétablir le texte du profil
En discuter avec Codex
Tu peux demander comment la consigne fonctionne ou demander à la modifier.
Rédaction proposée
Vers l’éditeur
Codex prépare une réponse
Stop
Question ou correction
Question ou correction…
Tâche d’exemple
Fiche
avec modification de fichiers
lecture seule
Première requête%@ · %@
Les requêtes envoyées à chaque étape sont disponibles dans l’historique de la fiche.
Un seul intervenant
Choix automatique selon les limites
En parallèle
L’un après l’autre
Intervenant et relecteur
Plusieurs tours
Les deux reçoivent le même énoncé indépendamment
 réalise · 
 relit
 vérifie la réponse
Jusqu’à %d tours · une seule réponse finale
Consignes de l’agent
Modèle de tâche
Exécution conjointe
Import de tickets
Transmission de la réponse
Accord sur plusieurs tours
Relecture du travail
Mode d’analyse
Assistant de l’éditeur
Exécute
Fais le déploiement
Montre le résultat
Indique le texte du message prêt.
Le bouton « %@ » existe déjà. Change l’intitulé ou le texte.
La liste contient déjà %d messages. Supprimes-en un pour en ajouter un autre.
Version %@ · build %@
Historique des versions…
Build ouvert
Version inconnue
L’historique des versions est indisponible
En attente de publication
Colle le code à usage unique depuis la console du serveur.
Le serveur n’a pas confirmé la connexion.
Le code d’enregistrement a expiré ou a déjà été utilisé.
Le serveur a refusé l’enregistrement du Mac.
Le serveur a renvoyé l’erreur %d.
Impossible de lire l’enregistrement du Mac dans le trousseau.
Impossible d’enregistrer l’inscription dans le trousseau (%d).
Supprimer l’agent « %@ » ?
Le profil « %@ » sera retiré du projet avec ses réglages et ses prompts.
Tâches à transmettre : %d. Leurs étapes, leur historique et leurs résultats seront conservés.
Ajoute d’abord un agent à qui les tâches peuvent être transmises.
Transmettre les tâches
Attends la fin des exécutions actives.
Supprimer l’agent
L’agent n’a pas renvoyé de résultat de vérification sans ambiguïté. Tu peux répéter la consigne.
Reste à préciser
Minuteur arrêté à 
Exécution en cours : 
 · total sur la tâche : 
Heure de la dernière décision : 
%d s
%d min
%d h
%d h %d min
Jetons de cette session : 
Jetons 
 · total 
Temps 
Pause 
En cours 
Impossible d’attribuer un groupe de processus distinct pour l’exécution.
Impossible de lire les informations sur les exécutions précédentes
L’enregistrement du processus de l’exécution précédente est endommagé
Impossible de vérifier le processus de l’exécution précédente · PID %d
Impossible de lire l’enregistrement du processus de l’exécution précédente
Application · 
Préparation des modifications · 
Vérifications · 
Réalisation · 
Relecture · 
Étape %d/2 · 
L’accès complet a été choisi.
Les fichiers supplémentaires exigent l’accès au dossier de travail.
L’isolation est indisponible. 
Le plan n’a pas pu être lu.
Les limites du travail exigent la file du dossier.
File de tri du projet
L’état de l’exécution précédente est en cours de vérification
La fiche a été retirée de la file via « Coordinateur ».
L’autorisation d’écriture attend la fin du processus de l’exécution précédente.
La requête exige un accès complet aux fichiers. La tâche « %@ » écrit en ce moment.
La tâche « %@ » travaille avec un accès complet. L’écriture est occupée pour l’instant.
Le chemin demandé « %@ » est occupé par la tâche « %@ ».
La modification des fichiers est désactivée dans les paramètres de l’agent.
Ajoute au projet un développeur à qui le cahier des charges peut être transmis.
Le projet compte plusieurs développeurs. Choisis le destinataire via « Transmettre ».
Chargement du matériel du ticket…
Impossible de préparer le matériel du ticket. 
Comparaison des limites de Codex et Claude Code…
Les limites de Codex et de Claude Code sont épuisées. Répète la consigne après la réinitialisation.
Précision du plan de vérifications…
Planifie l’écriture · lecture seule
L’intervenant a renvoyé une question vide.
Impossible de préciser le plan des vérifications générales. Les modifications des sources sont enregistrées.
File du dossier · 
Impossible d’enregistrer le plan de l’étape.
Application
Vérifications
Écriture
 · file du dossier · 
En file · 
Dépendance circulaire entre tâches. Vérifie les dépendances du plan.
La fiche de dépendance %@ est introuvable.
La dépendance « %@ » n’a pas de résultat réussi. La consigne est enregistrée dans le brouillon.
le résultat de la tâche « %@ »
la fin du processus de l’exécution précédente
 · le dossier de travail est occupé
%@ · attend la tâche « %@ »
Pour poursuivre les modifications, la liste exacte des fichiers est nécessaire. 
Les modifications préparées sont indisponibles.
Applique les modifications
Impossible d’enregistrer l’attribution.
Nouveau conflit dans « %@ ».
Préparent la réponse finale
Fichiers de l’étape
connexion
Après l’épuisement de la limite, il faut vérifier le résultat de la commande déjà lancée avant de continuer.
Attend la limite · 
Attend la limite · les intervenants disponibles ont épuisé leur limite
L’intervenant a renvoyé un résultat d’étape vide.
Impossible de préciser les fichiers des modifications. 
Impossible de continuer avec les limites d’écriture précédentes. 
Fichiers préparés : %@
L’exécution a été arrêtée par l’utilisateur. Réponses reçues : %d.
Le cahier des charges est enregistré. Le destinataire est indisponible. Choisis un développeur via « Transmettre ».
Pièce jointe · 
Question
Ouvrir l’image en taille réelle
Afficher dans le Finder — 
Un conflit subsiste dans « %@ ».
Le fichier a changé pendant l’application de « %@ ».
Le fichier a déjà changé.
 Vérifie les fichiers après ce retour arrière incomplet : 
Impossible de lire « %@ ».
Un fichier ordinaire « %@ » était attendu.
Le chemin vers « %@ » a changé.
Conflit de création, de suppression ou de format dans « %@ ».
Git n’a pas pu fusionner « %@ ».
jetons
minutes
consommation de jetons
temps travaillé
tous les projets
projet
Sans projet
Pas encore de mesures
La consommation de jetons et le temps apparaîtront après les exécutions : Codex et Claude Code indiquent les jetons à la fin et le temps est compté par le minuteur de la tâche.
Rien ne correspond aux filtres
Élargis la plage de dates ou retire le filtre par projet, service et modèle.
Statistiques de tous les projets
Mesure
Service
Codex et Claude
Tous les modèles
Période
Du
au
Réinitialiser les filtres
Total des jetons
temps 
Entrée
dont depuis le cache 
Sortie
par tâche 
Temps total
jetons 
Moyenne par tâche
Moyenne par session
Tâches
sessions %d
Consommation par jour
Temps par jour
%d j.
Jour
Consommation par heure
Temps par heure
heures de travail des agents
Heure
Par projet
tâches %d · sessions %d · 
Afficher uniquement le projet « %@ »
Tâches les plus coûteuses
Tâches les plus longues
%d premières
 · jetons 
 · temps 
Tâches
 et 
 · sessions %d · 
Entrée 
 · sortie 
Sombre
Clair
Beige
Non consulté
tâches : %d
tickets : %d
en cours : %d
aucune exécution
attendent une réponse : %d
non consultés : %d
Sélectionné
Travaille · 
Aucune exécution
Tickets %d · Tâches %d
Tickets : %d · Tâches internes : %d
Tickets : %d, tâches internes : %d
Éditeur de prompts…
Déplacer à gauche
Déplacer à droite
Supprimer l’agent…
Gestion de l’agent
Retirer l’étoile
Marquer d’une étoile
Travaille actuellement
%@, résultat non consulté
Tous les groupes
Sans groupe
La connexion 
Pour 
 aucun fichier de clé n’est indiqué.
Impossible d’ouvrir le fichier de clé 
Vérifie les droits sur le fichier de clé 
Format de clé incorrect 
Adresse de file incorrecte.
Le serveur n’a pas renvoyé de réponse HTTP.
 demande de recommencer l’actualisation plus tard.
%@ · HTTP %d. Recommence l’actualisation.
Le serveur est occupé. Recommence l’actualisation plus tard.
 a renvoyé un format de données inattendu.
Le serveur a renvoyé une liste de pages incomplète.
La file a changé pendant la lecture. Actualise-la encore une fois.
Numéro de ticket incorrect.
%@ a changé pendant le chargement. Recommence l’actualisation.
Impossible de finir de lire la conversation 
Le ticket n’a plus besoin de réponse de l’assistance.
Lecture des groupes du serveur…
Vérification des tickets nécessitant une réponse…
L’agent n’est plus disponible.
La file « À répondre » ne contient aucun ticket portant le numéro « %@ ».
Rien ne correspond au numéro « %@ » dans le groupe « %@ ». De tels tickets existent dans les groupes : 
Chargement de %d sur %d · %@
Actualisé à %@ · %d sur %d
. Chargement interrompu : 
Impossible d’actualiser. 
Numéro de ticket
Réinitialiser la recherche par numéro
Recherche par numéro de ticket dans le groupe choisi
Serveur
Tâches internes
À répondre
Groupe
Sur le serveur · %d
Sur le serveur · —
Chargés par l’agent · %d
Actualiser les tickets
Transmis au tri : %d
Trier · %d
Chargement arrêté.
Arrêter le chargement
Largeur du tableau
%d pour cent
Nouveau
En attente du client
En attente d’une décision externe
Résolu
Prêt pour la réalisation
En réalisation
Fermé
Non indiqué
Utilisateur
Système
Auteur non indiqué
Le serveur a renvoyé un format de ticket inattendu.
Responsable
Non attribué
Créé
Aucune donnée
Messages
Statut
Auteur
Détails du ticket
Conversation dans WMS
Le ticket n’a pas encore de messages.
Note interne
export · HTTP %d
La sortie JSON dépasse 1 Mo.
L’export n’indique pas le serveur WMS connecté.
 a changé. Actualise le ticket depuis le serveur ou récupère un export récent.
L’export est indisponible. Vérifie la durée de validité du lien.
Impossible de lire le JSON.
Adresse de ticket incorrecte.
Ligne %d : %@
L’heure de réinitialisation est indisponible
La réinitialisation a eu lieu
%d j %d h avant la réinitialisation
%d h %d min avant la réinitialisation
%d min avant la réinitialisation
< 1 min avant la réinitialisation
Chargement…
Ce fichier n’a pas pu être ouvert comme photo.
Mon profil
Langue de l’interface
Les textes non traduits restent en russe.
Apparence
Photo dans le chat
Choisir une photo…
Remplacer la photo…
Réinitialiser
Dictionnaire de dictée
L’orthographe correcte remplace les variantes reconnues. Énumère les variantes séparées par des virgules. Une nouvelle règle s’applique au prochain démarrage du micro.
Encore vide.
Modifier
Supprimer
Supprimer 
Ajouter une entrée
Orthographe correcte
Variantes de reconnaissance séparées par des virgules
Messages prêts
Boutons sous le champ de message de la fiche. Un appui insère le texte à l’endroit du curseur. L’intitulé peut rester vide — le bouton affichera alors le début de la phrase.
Ajouter un message
Texte du message
Intitulé du bouton, s’il faut plus court
Autorise AI - Command Center à utiliser le micro dans les réglages système.
La dictée s’est terminée avec du retard. Le texte reconnu est enregistré.
Dicter
Connexion…
Terminer
Reconnaissance…
Tu peux faire des pauses. Appuie sur « Terminer » quand le texte est prêt.
Assistance
Développeur
Responsable marketing
L’application s’est fermée pendant une exécution. Vérifie l’état de la tâche avant de recommencer.
Le catalogue n’a pas l’agent de projet « 
La version du fichier d’espace de travail n’est pas prise en charge.
Impossible d’ouvrir %@. %@
Le stockage est indisponible. %@
Impossible d’enregistrer les modifications. %@
Impossible d’enregistrer le brouillon. 
Le coordinateur a trouvé une exécution terminée sans résultat enregistré. La consigne a été restaurée dans le brouillon.
Les données source de la fiche ont changé. Compare l’ancien résultat avec le nouvel énoncé.
Indique le domaine et l’intervenant.
Le projet d’import est introuvable. Choisis un projet sur le tableau.
L’agent « %@ · %@ » est déjà dans le catalogue. Change l’intervenant ou le domaine avant l’import.
Impossible d’enregistrer les modifications.
Agent introuvable.
Un agent portant ce nom et ce domaine existe déjà dans le catalogue.
Attends d’abord la fin des tâches actives de l’agent.
Choisis un autre agent pour transmettre les tâches.
La tâche a été reprise par 
Espace de travail introuvable.
Aucune vérification n’est décrite pour les ressources communes.
Aucune destination de transfert n’est indiquée.
La destination ne peut être indiquée que pour un transfert.
L’intervenant n’a pas indiqué les fichiers à écrire.
Chemin « %@ » incorrect.
Le chemin « %@ » correspond au nom d’un fichier temporaire de l’éditeur.
Le chemin « %@ » exige la file du dossier de travail.
Le chemin « %@ » n’est pas un fichier ordinaire avec un seul lien.
« %@ » exige un répertoire parent existant.
la vérification du bac à sable de fichiers s’est terminée avec le code %d
Exécution
Transmission
Source mise à jour
Retirée de la file
Matériel du ticket
Plan de l’étape
Modifications appliquées
Copies des modifications
Transmis à la CLI
Transmis à l’agent
Reçu de l’agent
Limite de l’intervenant
Poursuite après la limite
Arrêté
Interrompu
Étape terminée
Précision du plan
Erreur d’exécution
Erreur de vérifications
Vérifications bloquées
Erreur de transmission
Action autorisée
Action refusée
Bilan
Travail
Relecture
accès complet
À trier
En file
Attend une réponse
Jetons
Temps
7 jours
30 jours
90 jours
Toute la période
Plage
Archiver automatiquement les tâches terminées
Agent de restauration
Archives des tâches
Les archives sont indisponibles.
Archiver la tâche
Les tâches terminées sans brouillon ni résultat non lu seront archivées.
Les archives sont vides
Archivée le %@
Certains identifiants de tâches sont en double dans l’espace de travail.
Restaurer sur le tableau
Pièces jointes
Choisir une tâche archivée
Jours depuis la dernière modification
Ajoute un agent au projet pour restaurer la tâche sur le tableau.
La tâche archivée est introuvable.
Aucune tâche trouvée
Paramètres du projet…
Impossible d’archiver la tâche. %@
Impossible de lire la conversation de la tâche.
La conversation est vide.
Rechercher dans les tâches et les conversations
Page précédente
Page suivante
Page %d
Brouillon
Choisis un agent du projet pour restaurer la tâche.
Connexions des agents…
Connexions des agents
Navigateur
Navigateur du projet
Ouvrir le navigateur du projet…
Connectez-vous au site dans cette fenêtre. Les agents utilisent la session du navigateur de ce projet.
Nom d’hôte dans ~/.ssh/config
Utilise les clés SSH de ce Mac et les clés d’hôte vérifiées.
Nom d’utilisateur FTP
Mot de passe FTP (Trousseau)
Exiger TLS
Saisissez une adresse commençant par http:// ou https://.
Saisissez un nom d’hôte SSH de ~/.ssh/config.
Saisissez un serveur FTP ou FTPS et un nom d’utilisateur.
Impossible d’enregistrer les connexions du projet.
Le mot de passe FTP contient des caractères de contrôle non valides.
Impossible d’enregistrer le mot de passe FTP dans le Trousseau (%d).
Impossible de lire le mot de passe FTP dans le Trousseau (%d).
Enregistrez le mot de passe FTP dans les réglages de connexion du projet.
Impossible de démarrer la connexion locale pour les outils du projet.
Action dans le navigateur
Commande SSH
Envoi de fichier par FTP
%d octets
L’agent a atteint sa limite après une action dans un système externe. Vérifiez le résultat avant de relancer.
Rapide
Ultrarapide
Vitesse
Normale
Vitesse de réponse pour %@ : l’accélération consomme le quota plus vite
Vitesse %@
Vitesse non appliquée
Valeur non admise dans agent.modelDefaults.%@.speed : « %@ ».
La vitesse %@ « %@ » est indisponible pour le modèle choisi : réinitialisée sur « Normale ».
Analyse de la demande
Lecture de fichiers
Recherche dans le projet
Recherche sur le Web
Utilisation d’un outil
Préparation d’un plan
Traitement de la demande
Dernière activité il y a %@
Tour %d sur %d
Session / tâche entière
Total
Non attribué
Lectures du cache %@ · sortie %@
Jetons utilisés pendant l’exécution
Les nouvelles tâches autorisées à écrire s’exécutent sans bac à sable pour les fichiers et utilisent la file d’attente d’écriture commune.
Aucun relais configuré.
"""#)
