/*
 * Accessible client-side validation.
 *  - Errors are announced: the error summary gets focus and is a role="alert" region
 *  - Each summary item links to its field (keyboard and screen reader friendly)
 *  - Inline errors are tied to fields with aria-describedby + aria-invalid
 *  - Success is announced with a polite live region, focus is not moved
 * Server-side validation (API) is still the source of truth.
 */
(function () {
  "use strict";

  const form = document.getElementById("apply-form");
  const summary = document.getElementById("error-summary");
  const summaryList = document.getElementById("error-summary-list");
  const status = document.getElementById("status");

  const NAME_PATTERN = /^[A-Za-z][A-Za-z' .-]{0,49}$/;
  const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

  function validDate(m, d, y) {
    const month = Number(m), day = Number(d), year = Number(y);
    if (!/^\d{1,2}$/.test(m) || !/^\d{1,2}$/.test(d) || !/^\d{4}$/.test(y)) return "format";
    const date = new Date(year, month - 1, day);
    const real = date.getFullYear() === year && date.getMonth() === month - 1 && date.getDate() === day;
    if (!real) return "format";
    if (date > new Date()) return "future";
    if (year < 1900) return "format";
    return "ok";
  }

  function validate() {
    const errors = [];
    const v = (id) => document.getElementById(id).value.trim();

    if (!v("firstName")) errors.push({ id: "firstName", errorId: "firstName-error", msg: "Enter your first name" });
    else if (!NAME_PATTERN.test(v("firstName"))) errors.push({ id: "firstName", errorId: "firstName-error", msg: "First name must only include letters, spaces, hyphens and apostrophes" });

    if (!v("lastName")) errors.push({ id: "lastName", errorId: "lastName-error", msg: "Enter your last name" });
    else if (!NAME_PATTERN.test(v("lastName"))) errors.push({ id: "lastName", errorId: "lastName-error", msg: "Last name must only include letters, spaces, hyphens and apostrophes" });

    const dob = validDate(v("dobMonth"), v("dobDay"), v("dobYear"));
    if (!v("dobMonth") && !v("dobDay") && !v("dobYear")) {
      errors.push({ id: "dobMonth", errorId: "dob-error", msg: "Enter your date of birth", group: ["dobMonth", "dobDay", "dobYear"] });
    } else if (dob === "format") {
      errors.push({ id: "dobMonth", errorId: "dob-error", msg: "Date of birth must be a real date, for example 04 12 1985", group: ["dobMonth", "dobDay", "dobYear"] });
    } else if (dob === "future") {
      errors.push({ id: "dobMonth", errorId: "dob-error", msg: "Date of birth must be in the past", group: ["dobMonth", "dobDay", "dobYear"] });
    }

    if (!v("county")) errors.push({ id: "county", errorId: "county-error", msg: "Select your county" });

    if (v("email") && !EMAIL_PATTERN.test(v("email"))) {
      errors.push({ id: "email", errorId: "email-error", msg: "Enter an email address in the correct format, like name@example.org" });
    }

    if (!form.querySelector('input[name="programs"]:checked')) {
      errors.push({ id: "prog-food", errorId: "programs-error", msg: "Select at least one program" });
    }

    return errors;
  }

  function clearErrors() {
    summary.hidden = true;
    summaryList.innerHTML = "";
    form.querySelectorAll(".field__error").forEach((el) => { el.hidden = true; el.textContent = ""; });
    form.querySelectorAll("[aria-invalid]").forEach((el) => el.removeAttribute("aria-invalid"));
  }

  function showErrors(errors) {
    errors.forEach((err) => {
      const inline = document.getElementById(err.errorId);
      inline.textContent = err.msg;      // CSS adds the visible "Error:" prefix
      inline.hidden = false;

      (err.group || [err.id]).forEach((fid) => {
        const field = document.getElementById(fid);
        if (field.type !== "checkbox") field.setAttribute("aria-invalid", "true");
      });

      const li = document.createElement("li");
      const a = document.createElement("a");
      a.href = "#" + err.id;
      a.textContent = err.msg;
      a.addEventListener("click", (e) => {
        e.preventDefault();
        document.getElementById(err.id).focus();
      });
      li.appendChild(a);
      summaryList.appendChild(li);
    });

    summary.hidden = false;
    summary.focus();
    document.title = "Error: Apply for Benefits – Sample Accessible Form";   // 2.4.2: title reflects state
  }

  form.addEventListener("submit", (e) => {
    e.preventDefault();
    clearErrors();
    status.textContent = "";

    const errors = validate();
    if (errors.length) {
      showErrors(errors);
      return;
    }

    document.title = "Apply for Benefits – Sample Accessible Form";
    // In the real app this posts to POST /api/applicants (see /api)
    status.textContent = "Application submitted. Your reference number is IA0000060011.";
    form.reset();
  });
})();
