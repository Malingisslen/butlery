# Telefonprovet: tangentbord i introduktionen och stängd registrering

- `onboarding_view.dart`: släpp fokus innan introduktionen går till nästa steg.
- `auth_error_mapper.dart`: `admin-restricted-operation` (registreringen avstängd i Firebase)
  får en egen text i stället för "Autentiseringsfel (kod)". Ny sträng i `app_sv.arb` och `app_en.arb`.
- `auth_account_changes.dart`: en nekad lösenordskontroll ger texten om obekräftad e-post.
- Router: `single` (tillgänglighet, lokalisering). Villkor: båda språken, ingen ändring av vem som släpps in.
- Verifiering: enhetstest för mappningen, introduktionsresan, analyze.

## I klartext
Tangentbordet försvinner när du trycker Nästa, och om registreringen är avstängd står det det.
