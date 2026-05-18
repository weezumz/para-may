const SUPABASE_URL = "https://luezvymnwssxofecdfrm.supabase.co";
const SUPABASE_ANON_KEY = "sb_publishable_zB56e07yslC0VK1MiS9Z0g_BHHkjEbM";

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
const form = document.querySelector("[data-reset-form]");
const passwordInput = document.querySelector("[data-password]");
const confirmInput = document.querySelector("[data-confirm-password]");
const submitButton = document.querySelector("[data-submit]");
const togglePassword = document.querySelector("[data-toggle-password]");
let recoverySessionReady = false;

function params() {
  const query = new URLSearchParams(window.location.search);
  const hash = new URLSearchParams(window.location.hash.replace(/^#/, ""));
  return {
    code: query.get("code") || hash.get("code"),
    accessToken: query.get("access_token") || hash.get("access_token"),
    refreshToken: query.get("refresh_token") || hash.get("refresh_token"),
    tokenHash: query.get("token_hash") || hash.get("token_hash"),
    type: query.get("type") || hash.get("type"),
    error: query.get("error") || hash.get("error"),
    errorDescription:
      query.get("error_description") || hash.get("error_description"),
  };
}

function setStatus(kind, title, message) {
  statusBox.className = `status is-${kind}`;
  statusTitle.textContent = title;
  statusMessage.textContent = message;
}

function setBusy(isBusy) {
  submitButton.disabled = isBusy;
  submitButton.textContent = isBusy ? "Updating..." : "Update password";
}

function clearUrlTokens() {
  window.history.replaceState({}, document.title, window.location.pathname);
}

async function establishRecoverySession() {
  const recovery = params();

  if (recovery.error) {
    throw new Error(
      recovery.errorDescription ||
        "Supabase rejected this password reset link.",
    );
  }

  if (recovery.type && recovery.type !== "recovery") {
    throw new Error("This link is not a password reset link.");
  }

  if (recovery.code) {
    const { error } = await client.auth.exchangeCodeForSession(recovery.code);
    if (error) {
      throw new Error(
        "This reset link was opened without its required browser session. Request a new reset link and open the latest email.",
      );
    }
    return;
  }

  if (recovery.tokenHash) {
    const { error } = await client.auth.verifyOtp({
      token_hash: recovery.tokenHash,
      type: "recovery",
    });
    if (error) throw error;
    return;
  }

  if (recovery.accessToken && recovery.refreshToken) {
    const { error } = await client.auth.setSession({
      access_token: recovery.accessToken,
      refresh_token: recovery.refreshToken,
    });
    if (error) throw error;
    return;
  }

  throw new Error("This reset link is missing its recovery token.");
}

async function init() {
  try {
    await establishRecoverySession();
    recoverySessionReady = true;
    clearUrlTokens();
    form.hidden = false;
    passwordInput.focus();
    setStatus(
      "success",
      "Reset link verified",
      "Choose a new password with at least 8 characters.",
    );
  } catch (error) {
    recoverySessionReady = false;
    form.hidden = true;
    setStatus(
      "error",
      "Reset link could not be used",
      error.message || "Request a new reset link from the Para app.",
    );
  }
}

togglePassword.addEventListener("click", () => {
  const showing = passwordInput.type === "text";
  passwordInput.type = showing ? "password" : "text";
  confirmInput.type = showing ? "password" : "text";
  togglePassword.textContent = showing ? "Show" : "Hide";
  togglePassword.setAttribute(
    "aria-label",
    showing ? "Show password" : "Hide password",
  );
});

form.addEventListener("submit", async (event) => {
  event.preventDefault();

  const password = passwordInput.value;
  const confirmation = confirmInput.value;

  if (!recoverySessionReady) {
    setStatus(
      "error",
      "Reset link could not be used",
      "Request a new reset link and open the latest email.",
    );
    return;
  }

  if (password.length < 8) {
    setStatus("error", "Password is too short", "Use at least 8 characters.");
    passwordInput.focus();
    return;
  }

  if (password !== confirmation) {
    setStatus("error", "Passwords do not match", "Re-enter the same password in both fields.");
    confirmInput.focus();
    return;
  }

  setBusy(true);
  try {
    const { error } = await client.auth.updateUser({ password });
    if (error) throw error;
    await client.auth.signOut();
    form.hidden = true;
    setStatus(
      "success",
      "Password updated",
      "Your Para password has been changed. Open the app and sign in with the new password.",
    );
  } catch (error) {
    setStatus(
      "error",
      "Password was not updated",
      error.message || "Request a new reset link and try again.",
    );
  } finally {
    setBusy(false);
  }
});

init();
