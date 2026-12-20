# MUBASE — Billets Événements (PWA indépendante)

Système de billets QR **100 % indépendant** de l'application de gestion.
Statique (HTML/JS) + base Supabase. Aucun backend à maintenir, hébergeable gratuit.

## Fonctionnalités

- **Admin** (`index.html`) : connexion, création d'événements, génération de billets (Standard/VIP, prix + devise), stats temps réel, liste filtrable, vendre/annuler.
- **Impression** (`print.html?event=ID`) : feuilles A4 de 10 bracelets avec QR réels — le design validé.
- **Contrôle entrée** (`scan.html`) : page publique pour l'agent — caméra, lecteur USB ou saisie. Un billet = une entrée, tout est journalisé (qui/quand/appareil).

## Mise en place (une seule fois)

### 1. Créer le projet Supabase (gratuit)

1. https://supabase.com → **New project** (région la plus proche).
2. Attendre ~2 min que la base soit prête.

### 2. Créer les tables

Dashboard → **SQL Editor** → New query → coller tout le contenu de `supabase/schema.sql` → **Run**.

### 3. Créer votre compte admin

Dashboard → **Authentication** → **Users** → **Add user** → email + mot de passe (coche "Auto Confirm User").

### 4. Configurer `config.js`

Dashboard → **Project Settings** → **API** :
- `VITE...` non — copiez `Project URL` → `url`
- copiez `anon public` key → `anonKey`

Éditez `config.js` avec ces 2 valeurs.

### 5. Héberger (gratuit)

**Option Vercel** (recommandé) :
1. https://vercel.com → compte GitHub → **Add New → Project** → importez ce dossier (ou glissez-déposez sur https://app.netlify.com/drop).
2. Aucun build nécessaire — déploiement immédiat.

**Alternative** : glissez le dossier sur https://app.netlify.com/drop — instantané.

### 6. Utilisation

- Admin : `https://votre-site/` → login → créer l'événement → générer les billets → **Imprimer billets**.
- Agent entrée : `https://votre-site/scan.html` → à ouvrir sur le téléphone/PC de la porte. **À faire une fois** : "Ajouter à l'écran d'accueil" pour le mode app.

## Structure

```
index.html      Admin (login, événements, billets, stats)
print.html      Impression bracelets A4 (QR réels)
scan.html       Contrôle d'entrée (caméra / USB / saisie)
config.js       URL + clé Supabase (à remplir)
sw.js           Service worker (mode hors-ligne partiel)
manifest.webmanifest
assets/         Photos bracelet, logo, libs QR
supabase/schema.sql   Tables + fonctions (à exécuter 1×)
```

## Sécurité

- Les tables ne sont accessibles qu'aux utilisateurs connectés (RLS).
- Le scan passe par une fonction `scan_ticket()` atomique — impossible de valider deux fois le même billet, même en simultané.
- Chaque scan est journalisé : code billet, résultat, appareil, horodatage.
- La clé `anon` est publique par design — elle ne permet que le scan, pas la gestion.
