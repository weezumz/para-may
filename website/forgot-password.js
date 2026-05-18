const SUPABASE_URL = "https://luezvymnwssxofecdfrm.supabase.co";
const SUPABASE_ANON_KEY = "sb_publishable_zB56e07yslC0VK1MiS9Z0g_BHHkjEbM";
const RESET_REDIRECT = "https://para-transit-app.vercel.app/reset-password";

const { createClient } = supabase;
const client = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
  auth: {
    detectSessionInUrl: false,
    flowType: "implicit",
    persistSession: false,
  },
});

const statusBox = document.querySelector("[data-status]");
const statusTitle = document.querySelector("[data-status-title]");
const statusMessage = document.querySelector("[data-status-message]");
const form = document.querySelector("[data-fp-form]");
const emailInput = document.querySelector("[data-email]");
const submitButton = document.querySelector("[data-submit]");

function setStatus(kind, title, message) {
  statusBox.hidden = false;
  statusBox.className = `status is-${kind}`;
  statusTitle.textContent = title;
  statusMessage.textContent = message;
}

function setBusy(isBusy) {
  submitButton.disabled = isBusy;
  emailInput.disabled = isBusy;
  submitButton.textContent = isBusy ? "Sending..." : "Send reset link";
}

form.addEventListener("submit", async (e) => {
  e.preventDefault();

  const email = emailInput.value.trim();
  if (!email) return;

  setBusy(true);
  try {
    const { error } = await client.auth.resetPasswordForEmail(email, {
      redirectTo: RESET_REDIRECT,
    });
    if (error) throw error;

    form.hidden = true;
    setStatus(
      "success",
      "Check your inbox",
      `We sent a reset link to ${email}. Click the link in the email to set a new password. It expires in 1 hour.`
    );
  } catch (err) {
    setStatus(
      "error",
      "Could not send reset link",
      err.message || "Please try again or contact support."
    );
    setBusy(false);
  }
});
