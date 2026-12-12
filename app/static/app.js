async function loadStatus() {
  const servicesEl = document.getElementById("services-grid");
  const incidentsEl = document.getElementById("incidents-list");

  try {
    const res = await fetch("/api/v1/status");
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const data = await res.json();

    servicesEl.innerHTML = data.services
      .map(
        (svc) => `
        <article class="card">
          <div class="card-head">
            <h3>${escapeHtml(svc.name)}</h3>
            <span class="pill ${escapeHtml(svc.status)}">${escapeHtml(svc.status)}</span>
          </div>
          <p>${escapeHtml(svc.description)}</p>
        </article>`
      )
      .join("");

    if (!data.incidents.length) {
      incidentsEl.innerHTML = '<li class="empty">All systems nominal. No incidents recorded.</li>';
    } else {
      incidentsEl.innerHTML = data.incidents
        .map(
          (inc) => `
          <li>
            <div>
              <span class="pill ${escapeHtml(inc.severity)}">${escapeHtml(inc.severity)}</span>
              <strong>${escapeHtml(inc.service_name)}</strong> — ${escapeHtml(inc.summary)}
            </div>
            <time>${escapeHtml(inc.created_at)}</time>
          </li>`
        )
        .join("");
    }
  } catch (err) {
    servicesEl.innerHTML = `<div class="card">Unable to reach API: ${escapeHtml(err.message)}</div>`;
  }
}

function escapeHtml(value) {
  return String(value)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

document.addEventListener("DOMContentLoaded", () => {
  loadStatus();

  const refreshBtn = document.getElementById("refresh-btn");
  refreshBtn?.addEventListener("click", loadStatus);

  const form = document.getElementById("incident-form");
  const feedback = document.getElementById("form-feedback");

  form?.addEventListener("submit", async (event) => {
    event.preventDefault();
    feedback.className = "feedback";
    feedback.textContent = "Publishing incident update...";

    const payload = {
      service_name: document.getElementById("service_name").value,
      severity: document.getElementById("severity").value,
      summary: document.getElementById("summary").value.trim(),
    };

    try {
      const res = await fetch("/api/v1/incidents", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      if (!res.ok) {
        const errBody = await res.json().catch(() => ({}));
        throw new Error(errBody.error || `HTTP ${res.status}`);
      }
      document.getElementById("summary").value = "";
      feedback.textContent = "Incident persisted to RDS Multi-AZ.";
      await loadStatus();
    } catch (err) {
      feedback.className = "feedback error";
      feedback.textContent = `Submission failed: ${err.message}`;
    }
  });
});
