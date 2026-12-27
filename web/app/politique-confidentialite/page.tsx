import {
  A,
  H2,
  Lead,
  LegalPage,
  Li,
  P,
  Ul,
  legalMetadata,
} from '../../components/legal/LegalPage';

export const metadata = legalMetadata('/politique-confidentialite');

/// Every factual claim here is traceable to the code, not to the docs — the docs
/// were measured wrong in three places while this was written (see
/// docs/design/legal-l1.md §11). In particular: the PRD lists Crashlytics and
/// ~20 analytics events as V1 and **no analytics exists**, so this page says the
/// opposite, truthfully.
///
/// **CORRECTED 2026-08-18, and the correction is the lesson.** Two claims here
/// were true when written and were made false by later changes that had no
/// reason to look at this file:
///
///   · « aucun rapport de plantage tiers — pas de Sentry » — Sentry landed on
///     web and backend afterwards, and the bundle served from myweli.com posts
///     to ingest.de.sentry.io;
///   · « aucun journal applicatif » — true on the old host, false on Cloud Run,
///     which logs the IP, the user agent and the request URL of every call.
///
/// So being traceable to the code **at the time of writing** is not enough for a
/// page that is a legal representation: a negative claim ("we do not do X") has
/// to be re-verified against the DEPLOYED artifact whenever X could have been
/// added. State positively what we do wherever we can — a description that
/// grows stale reads as out of date; a denial that grows stale is a false
/// statement to users and to the App Store.
///
/// **CORRECTED 2026-10-26 (BACKLOG B0.4)** — the same lesson a third time:
/// « Google Cloud enregistre … votre adresse IP » was true until 2026-10-07,
/// when api.myweli.com moved behind the Cloudflare front door. Measured: 60 of
/// 60 Cloud Run request logs sampled carried a Cloudflare address. The visitor's
/// address reaches Cloudflare; our server reads it (CF-Connecting-IP) only for
/// the sign-in limiter, stored as a truncated SHA-256 and pruned daily
/// (`kRateLimitRetention`, one day, by the 03:30 UTC maintenance job).
export default function Page() {
  return (
    <LegalPage slug="/politique-confidentialite">
      <Lead>
        MyWeli met en relation des clients et des salons de beauté en Côte
        d’Ivoire. Nous collectons le minimum nécessaire pour prendre et tenir un
        rendez-vous — et nous ne faisons ni publicité, ni profilage, ni analyse
        comportementale.
      </Lead>

      <H2>Ce que nous ne faisons pas</H2>
      <P>
        Cette liste est vérifiable dans notre code, et nous la plaçons en premier
        parce qu’elle répond à la plupart des questions&nbsp;:
      </P>
      <Ul>
        <Li>
          aucun outil de mesure d’audience — pas de Google Analytics, pas de
          PostHog, pas de Mixpanel&nbsp;;
        </Li>
        <Li>
          aucun profilage, aucun score, aucune décision automatisée à votre
          sujet&nbsp;;
        </Li>
        <Li>aucun SDK publicitaire, aucun traceur, aucun cookie publicitaire&nbsp;;</Li>
        <Li>
          aucun suivi entre sites ni entre applications, et aucun identifiant
          publicitaire&nbsp;;
        </Li>
        <Li>
          aucune donnée bancaire&nbsp;: MyWeli ne détient jamais vos fonds.
          L’acompte se paie directement au salon par Mobile Money.
        </Li>
      </Ul>

      <H2>Journaux techniques et rapports d’erreur</H2>
      <P>
        Faire fonctionner un service impose d’en conserver la trace, et nous
        préférons le dire plutôt que de le taire&nbsp;:
      </P>
      <Ul>
        <Li>
          <strong>Journaux de requêtes.</strong> Chaque appel à notre API —
          depuis l’application comme depuis le site — passe d’abord par le
          réseau de <strong>Cloudflare</strong>, qui reçoit votre{' '}
          <strong>adresse IP</strong> pour acheminer la requête jusqu’à notre
          serveur. Notre hébergeur, Google Cloud, enregistre ensuite pour chaque
          appel la date, l’adresse de la page demandée, le code de réponse et le
          navigateur ou l’application utilisée&nbsp;; l’adresse IP qu’il voit
          est celle de Cloudflare, pas la vôtre. Quand vous faites une
          recherche, qu’un salon cherche dans sa liste de clients ou que notre
          équipe cherche un compte, l’adresse demandée contient le texte saisi,
          qui peut être un nom, un numéro de téléphone ou une adresse e-mail.
          Ces journaux servent au diagnostic et à la sécurité, et
          sont supprimés automatiquement au bout
          de <strong>30 jours</strong>. Pour limiter les tentatives de connexion
          répétées, notre serveur lit aussi l’adresse IP que Cloudflare lui
          transmet&nbsp;: il n’en conserve qu’une empreinte, jamais l’adresse en
          clair, effacée au plus tard sous <strong>deux jours</strong>.
        </Li>
        <Li>
          <strong>Rapports d’erreur.</strong> Lorsqu’une page ou notre serveur
          rencontre une erreur, un rapport technique est transmis à{' '}
          <strong>Sentry</strong>, dont les serveurs sont en{' '}
          <strong>Allemagne</strong> — depuis le site, depuis notre serveur, et
          depuis l’application mobile. Ce rapport contient le message d’erreur, sa
          trace technique, l’adresse de la page — <strong>sans</strong> ce qui
          suit le «&nbsp;?&nbsp;» — et le type d’appareil. Nous en retirons
          activement votre identité, vos cookies et vos saisies avant l’envoi.
          Nous n’envoyons <strong>aucun</strong> rapport à Sentry lorsque rien
          n’a échoué&nbsp;: ce n’est pas un outil de mesure d’audience. Les
          fonctions de Sentry qui compteraient les visites ou les sessions sont{' '}
          <strong>désactivées</strong> dans notre configuration, et un test le
          vérifie sur le site réellement publié.
        </Li>
      </Ul>

      <H2>Les données que nous traitons</H2>
      <P>
        <strong>Votre identité</strong> — nom, téléphone et adresse e-mail. Un
        compte client peut aussi avoir une photo de profil&nbsp;: celle que vous
        ajoutez dans l’application ou, si vous vous connectez avec Google, celle
        de votre compte Google, dont nous gardons seulement le lien. Une photo
        que vous ajoutez est enregistrée à une adresse web publique mais
        difficile à deviner&nbsp;; aucun salon ni aucun autre client ne la voit.
        Si vous la changez, nous effaçons l’ancienne, au mieux&nbsp;: si notre
        stockage est indisponible à cet instant, elle peut subsister jusqu’à la
        suppression de votre compte. Ces informations servent à créer et
        sécuriser votre compte, et votre numéro à permettre aux salons où vous
        réservez de vous joindre.
      </P>
      <P>
        <strong>Votre connexion</strong> — l’identifiant technique fourni par
        Google ou Apple, et les codes à usage unique — conservés sous forme
        d’empreinte irréversible, jamais en clair, et valables cinq minutes.
        Chaque code est ensuite effacé au plus tard deux jours après, avec
        l’adresse e-mail ou le numéro auquel il a été envoyé. Si vous vous
        connectez avec Apple, nous pouvons aussi garder le jeton qu’Apple nous
        remet, pour lui demander de révoquer votre autorisation quand vous
        supprimez votre compte. Si vous vous connectez avec Google, Google reçoit
        aussi votre adresse IP, et peut s’en servir pour estimer votre région,
        contre la fraude.
      </P>
      <P>
        <strong>Vos rendez-vous</strong> — date, salon, prestations, montants, et
        les notes que vous ajoutez à la réservation. Le salon où vous réservez
        voit, sur ce rendez-vous, votre nom, vos notes et le numéro enregistré sur
        votre compte, pour vous contacter et préparer votre venue. Le numéro
        n’apparaît plus sur le rendez-vous 30&nbsp;jours après sa date, ni après la
        suppression de votre compte. Une note peut parler de votre santé, par
        exemple d’une allergie&nbsp;: n’écrivez que ce que le salon doit savoir.
      </P>
      <P>
        <strong>Votre acompte</strong> — la capture d’écran que vous transmettez
        au salon comme preuve de paiement. Elle est conservée dans un espace privé
        et n’est consultable que par vous, par le salon concerné et, en cas de
        litige, par notre équipe. Cette image peut contenir votre numéro Mobile
        Money&nbsp;: nous ne le collectons pas comme donnée, mais il peut figurer
        dans le fichier que vous envoyez.
      </P>
      <P>
        <strong>Votre compte, vu par notre équipe</strong> — pour répondre à une
        demande que vous nous adressez, traiter une réclamation ou appliquer nos
        conditions d’utilisation, notre équipe peut consulter votre nom, votre
        adresse e-mail, votre numéro, la façon dont vous vous connectez, la date
        de création et l’état de votre compte, ainsi que vos rendez-vous&nbsp;:
        leur date, leur salon, leur état et leur montant.
      </P>
      <P>
        <strong>Vos avis</strong> — votre nom d’affichage, votre note, votre texte
        et vos photos, publiés avec leur date, la prestation, la personne qui
        s’est occupée de vous et la mention «&nbsp;Réservation vérifiée&nbsp;».
        Si vous signalez un avis, nous gardons votre signalement, avec le motif
        que vous indiquez, pour l’examiner.
      </P>
      <P>
        <strong>Vos favoris</strong> — les salons que vous gardez en favori, liés
        à votre compte et effacés avec lui.
      </P>
      <P>
        <strong>Votre fiche chez le salon</strong> — nom, historique de visites,
        ainsi que les étiquettes et les notes que le salon rédige à votre sujet
        pour vous suivre d’une visite à l’autre. Elle peut aussi contenir votre
        numéro, s’il était vérifié ou si le salon l’a saisi lui-même.
      </P>
      <P>
        <strong>Vos notifications</strong> — l’identifiant technique de votre
        appareil, vos préférences, et l’historique des notifications sur vos
        rendez-vous, que vous retrouvez dans MyWeli. Si vous êtes professionnel
        et autorisez les notifications dans votre navigateur, il reçoit un
        identifiant de notification (Firebase Cloud Messaging), supprimé quand
        vous les coupez ou vous déconnectez.
      </P>
      <P>
        <strong>Nos messages</strong> — aucun SMS ni message WhatsApp n’est
        envoyé aujourd’hui (voir plus bas), et nous n’enregistrons rien tant que
        l’envoi est désactivé. Quand il sera activé, nous garderons, pour chaque
        message transactionnel que nous tentons d’envoyer, le numéro
        destinataire et son contenu, pendant 90&nbsp;jours, comme preuve d’envoi
        et pour le support.
      </P>
      <P>
        <strong>Si vous êtes professionnel</strong>, vous nous transmettez en
        outre des documents de vérification&nbsp;: des pièces d’identité et
        d’immatriculation, une photo de votre visage et un justificatif
        d’adresse. Ils sont stockés dans un espace privé et séparé, ne sont
        jamais publiés, et ne sont consultables que par un administrateur MyWeli
        au moyen d’un lien signé valable cinq minutes. Chaque consultation est
        journalisée. Ils sont effacés si vous supprimez votre compte, et un
        document que vous remplacez l’est dès son remplacement. Cet effacement
        est fait <strong>au mieux</strong>&nbsp;: si notre stockage est
        indisponible lors de la suppression, ou lorsque vous remplacez ou
        renvoyez un document, un fichier peut subsister dans notre stockage
        privé, jamais publié. Si vous supprimez votre compte, chaque salon dont
        vous êtes propriétaire est retiré du public. Son nom et son historique —
        rendez-vous et avis — restent, pour vos clients&nbsp;; ses numéros de
        téléphone, WhatsApp et Mobile Money et son adresse sont effacés, ainsi
        que son point sur la carte.
      </P>

      <P>
        <strong>Votre position</strong> — si vous l’autorisez, l’application et le
        site l’utilisent pour centrer la carte et vous proposer les salons
        proches. Les coordonnées d’un client ne nous sont jamais transmises, et
        nous n’en conservons aucune. Dans l’application, «&nbsp;Près de
        moi&nbsp;» cherche sur votre téléphone la commune la plus proche. Comme
        une commune que vous choisissez dans la liste, son nom figure ensuite
        dans l’adresse de vos recherches, sans rien qui désigne votre compte, et
        reste 30&nbsp;jours dans les journaux de requêtes décrits plus haut. Pour
        dessiner la carte autour de vous, votre appareil demande à CARTO les
        images de ce quartier&nbsp;: CARTO voit donc la zone affichée, avec votre
        adresse IP. Vous pouvez refuser, ou la retirer à tout moment dans les
        réglages de votre téléphone — la recherche par commune continue de
        fonctionner. Un
        professionnel qui place le point de son salon nous transmet, lui, cette
        position&nbsp;: elle est publique, puisqu’elle sert à vous y conduire.
      </P>

      <H2>Ce qui est public</H2>
      <P>
        La fiche d’un salon — nom, adresse, téléphone, WhatsApp, coordonnées
        géographiques, photos, équipe, et le numéro Mobile Money servant à
        recevoir les acomptes — est consultable sans compte, y compris par les
        moteurs de recherche. Si vous exercez à domicile, ces informations peuvent
        vous identifier personnellement&nbsp;: n’y publiez que ce que vous
        acceptez de rendre public.
      </P>

      <H2>Où vos données sont hébergées</H2>
      <P>
        Nos serveurs applicatifs et notre base de données sont hébergés par
        Google Cloud à <strong>Paris, en France</strong>&nbsp;; le site web par
        Vercel&nbsp;; les fichiers — photos, captures d’écran, pièces
        justificatives — par Cloudflare R2, dont les serveurs sont répartis
        mondialement. Chaque appel à notre API passe aussi par le réseau
        mondial de Cloudflare avant d’atteindre Paris.{' '}
        <strong>Vos données sortent donc de Côte d’Ivoire</strong>&nbsp;: la
        base de données et l’API sont dans l’Union européenne, le site est servi
        depuis les États-Unis, et les fichiers comme le passage de vos requêtes
        vers l’API empruntent le réseau de Cloudflare.
      </P>

      <H2>Qui d’autre les reçoit</H2>
      <P>
        Les salons où vous réservez, pour ce que décrivent «&nbsp;Vos
        rendez-vous&nbsp;», «&nbsp;Votre acompte&nbsp;» et «&nbsp;Votre fiche
        chez le salon&nbsp;». Un salon peut vous appeler ou vous écrire, par
        exemple sur WhatsApp, avec sa propre application. À part eux, uniquement
        des prestataires techniques, chacun pour une fonction
        précise&nbsp;: Cloudflare (le passage de chaque appel à notre API, et le
        stockage des fichiers), Firebase Cloud Messaging (notifications), Resend
        (e-mails, hébergé aux États-Unis), Google et Apple (connexion), Sentry
        (rapports d’erreur, ci-dessus), et CARTO pour les fonds de carte —
        l’affichage d’une carte transmet votre adresse IP à CARTO. Nos
        hébergeurs, Google Cloud et Vercel, sont nommés plus haut.
      </P>
      <P>
        Chacun de ces prestataires est lié à nous par ses conditions de
        traitement des données, acceptées sur nos comptes, et assure à vos
        données une protection au moins équivalente à celle que décrit cette
        page. <strong>Nous ne vendons ni ne louons aucune donnée.</strong>
      </P>
      <P>
        <strong>Aucun SMS ni message WhatsApp n’est envoyé aujourd’hui.</strong>{' '}
        L’envoi est désactivé au niveau du serveur&nbsp;; nous ne transmettons
        aucun numéro de téléphone à un opérateur de messagerie. Lorsque ce service
        sera activé — après notre immatriculation — le prestataire sera{' '}
        <strong>Termii</strong>, et cette page sera mise à jour avant le premier
        message, pas après.
      </P>

      <H2>Cookies</H2>
      <P>
        Le site dépose des cookies <strong>strictement nécessaires</strong>, et
        rien d’autre. Sur les pages publiques&nbsp;— accueil, recherche, pages de
        salon, pages légales —&nbsp;<strong>aucun cookie n’est déposé</strong>.
        Une fois connecté&nbsp;: deux cookies pour une session client, trois pour
        une session professionnelle — jamais les deux à la fois. Ceux-là sont{' '}
        <strong>inaccessibles au JavaScript</strong>, transmis uniquement en
        HTTPS, et limités à notre site.
      </P>
      <P>
        Deux exceptions, et elles ne se déclenchent que si vous les
        déclenchez. Là où «&nbsp;Continuer avec Google&nbsp;» est proposé, ce
        bouton est d’abord <strong>le nôtre</strong>, et rien n’est demandé à
        Google. Ce n’est qu’en le touchant que le script de Google est chargé,
        qu’il affiche à son tour son bouton officiel, et qu’il dépose son propre
        cookie <strong>g_state</strong>. Ce cookie est déposé par Google et non
        par nous, il <strong>est</strong> lisible par le JavaScript de la page,
        et charger ce script transmet à Google votre adresse IP et votre
        navigateur.
      </P>
      <P>
        La seconde est «&nbsp;Continuer avec Apple&nbsp;», et elle fonctionne de
        la même façon&nbsp;: le bouton est le nôtre, et ce n’est qu’en le
        touchant que le script d’Apple est chargé depuis{' '}
        <strong>appleid.cdn-apple.com</strong>, ce qui transmet à Apple votre
        adresse IP et votre navigateur. Apple ne dépose pas de cookie sur ce
        site.
      </P>
      <P>
        Autrement dit&nbsp;: <strong>tant que vous ne choisissez pas l’un de
        ces deux moyens de connexion, rien n’est envoyé ni à Google ni à
        Apple</strong>&nbsp;— y compris sur les pages de connexion et
        d’inscription. Ce n’était pas le cas auparavant&nbsp;: le
        script se chargeait dès l’ouverture de la page, donc avant tout choix de
        votre part. Nous l’avons corrigé dans le logiciel plutôt que dans cette
        page&nbsp;— c’était le 21 août 2026.
      </P>
      <P>
        Il n’existe aucun cookie de mesure d’audience ni de publicité. C’est
        pourquoi vous ne voyez pas de bandeau de consentement&nbsp;: tout ce que
        nous déposons est strictement nécessaire au service que vous demandez,
        et ce qui ne vient pas de nous&nbsp;— le script de Google, celui
        d’Apple&nbsp;— n’arrive qu’après que vous avez choisi ce moyen de
        connexion.
        L’application, elle, conserve votre session dans le coffre-fort du
        système d’exploitation.
      </P>

      <H2>Vos droits</H2>
      <P>
        Vous pouvez à tout moment consulter, corriger, exporter ou supprimer vos
        données, sans nous écrire&nbsp;: dans l’application MyWeli, depuis{' '}
        <strong>Profil → Exporter mes données</strong> et{' '}
        <strong>Profil → Supprimer mon compte</strong>&nbsp;; dans
        l’application MyWeli Pro, le propriétaire du salon depuis{' '}
        <strong>Profil → Mes données</strong>, et chacun depuis{' '}
        <strong>Profil → Supprimer mon compte</strong>&nbsp;; sur le web,
        depuis <A href="/mon-compte">Mon compte</A> pour un compte client, et
        depuis <strong>Profil → Compte</strong> une fois connecté avec votre
        compte professionnel (l’export y est réservé au propriétaire du salon).
      </P>
      <P>
        Si vous ne pouvez plus vous connecter à votre compte, ou si votre accès
        à l’équipe d’un salon vous a été retiré, écrivez-nous depuis la page{' '}
        <A href="/support">Aide &amp; Support</A>&nbsp;: nous vous répondrons
        pour vérifier, depuis l’adresse e-mail de votre compte, qu’il s’agit
        bien de votre compte&nbsp;; cette vérification faite, nous confirmerons
        sa suppression, aux mêmes conditions que si vous la faisiez vous-même.
        Une différence&nbsp;: si une réclamation est en cours à propos de l’un
        de vos rendez-vous, nous attendons qu’elle soit close avant de supprimer
        votre compte.
      </P>
      <P>
        La page <A href="/suppression-compte">Supprimer votre compte</A> décrit
        en détail ce qui est supprimé, ce qui est anonymisé et ce qui est
        conservé — parce qu’une suppression décrite en une phrase serait
        inexacte. Pour le faire vous-même, une seule condition&nbsp;: annulez
        vos rendez-vous à venir avant, pour ne pas laisser un salon avec un
        créneau qu’il ne peut plus vous attribuer.
      </P>

      <H2>Conservation</H2>
      <P>
        Nous conservons vos données tant que votre compte existe. Si un salon
        est supprimé, vos rendez-vous, vos avis et votre fiche chez lui le sont
        avec lui. Certaines informations survivent volontairement à sa
        suppression — le journal
        d’envoi de nos messages, indexé par numéro de téléphone&nbsp;; votre
        éventuelle opposition à être recontacté, précisément pour qu’elle
        continue de vous protéger&nbsp;; et les étiquettes et notes qu’un salon a
        rédigées sur sa fiche client, qui lui appartiennent et restent attachées
        à une fiche désormais anonyme. La page ci-dessus les énumère.
      </P>
      <P>
        <strong>Si vous supprimez un compte professionnel</strong>, chaque salon
        dont vous étiez propriétaire reste dans notre base, caché du
        public&nbsp;: son nom, sa description, ses prestations, ses horaires, son
        équipe, ses rendez-vous, son fichier clients et ses avis, ainsi que sa
        commune et sa ville. Les membres de son équipe y gardent accès. Ses
        photos — galerie, logo, avant/après, photos de l’équipe — ne sont plus
        affichées au public sur MyWeli, mais restent accessibles à leur adresse
        existante pour qui la connaît. Le journal des décisions de notre équipe
        sur ce compte et ses salons — vérification d’identité acceptée ou
        refusée, avec le motif écrit d’un refus, suspension d’un salon avec son
        motif — est conservé de même. Restent aussi, jusqu’à ce qu’ils soient
        retirés&nbsp;: les e-mails reçus par notre équipe lorsqu’un salon validé
        a changé d’adresse, de téléphone ou de point sur la carte, dans notre
        messagerie&nbsp;; une invitation qu’un autre salon vous avait envoyée et
        que vous n’aviez pas acceptée, avec votre adresse e-mail&nbsp;; votre
        fiche de collaborateur dans l’équipe d’un salon dont vous étiez
        seulement membre (nom, photo).{' '}
        <strong>
          Le salon et ses photos sont supprimés 90 jours après la suppression
          du compte
        </strong>
        , et les motifs écrits de nos décisions au plus tard à cette date&nbsp;;
        la trace de chaque décision, sans motif, est conservée. Les e-mails
        reçus par notre équipe, l’invitation et la fiche de collaborateur
        restent jusqu’à ce qu’ils soient retirés.
      </P>
      <P>
        Le journal des actions de l’équipe d’un salon garde des identifiants
        techniques, les rôles, la date de chaque action et les recherches faites
        dans sa liste de clients. Il est supprimé avec le salon, et le texte
        recherché est effacé au bout de 90 jours. Le texte recherché peut être
        le nom ou le numéro d’un client.
      </P>

      <H2>Nous contacter</H2>
      <P>
        Pour toute question sur vos données, écrivez-nous depuis{' '}
        <strong>Profil → Aide &amp; Support</strong> dans l’application. Les
        coordonnées de l’éditeur figurent dans les{' '}
        <A href="/mentions-legales">mentions légales</A>.
      </P>
    </LegalPage>
  );
}
