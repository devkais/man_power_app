/// API pública de `tutorial`: lo que otros módulos pueden leer o accionar.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
library;

export '../presentation/tutorial_state.dart'
    show TutorialBienvenida, TutorialEnPaso, TutorialInactivo, TutorialState;
export '../presentation/tutorial_view_model.dart'
    show TutorialViewModel, tutorialViewModelProvider;
