Projekt: {{project.name}}

Kort-id: {{task.id}}

Kort på agentics.dk: {{task.url}}

## Fejlen på kortet

**{{task.title}}**

{{task.description}}

## Diagnosen fra station 1

{{line.undersoeg.result}}

---

Ret præcis den fejl diagnosen beskriver, med en fokuseret test der fejler før og
består efter, som beskrevet i `system.md`. Er testen og typecheck grønne, åbner du et
pull request; ellers stopper du med grunden. Accepten er et PR der findes på GitHub —
ikke din besked.
