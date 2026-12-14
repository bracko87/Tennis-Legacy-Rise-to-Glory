/**
 * Register.tsx
 *
 * Premium manager registration connected to the Tennis Legacy Supabase Auth
 * project. Manager metadata is copied into public.profiles by the database
 * signup trigger.
 */

import type { FormEvent } from 'react'
import { useEffect, useMemo, useRef, useState } from 'react'
import { Link, useLocation, useNavigate, useSearchParams } from 'react-router'
import {
  ArrowLeft,
  ArrowRight,
  Check,
  Eye,
  EyeOff,
  LockKeyhole,
  Mail,
  RefreshCw,
  ShieldCheck,
  UserRound,
} from 'lucide-react'

import AppButton from '../../components/common/AppButton'
import FormField from '../../components/common/FormField'
import GameConfirmDialog from '../../components/common/GameConfirmDialog'
import { clearStoredReferralCode, getReferralBrowserHash, getStoredReferralCode } from '../../lib/referrals'
import { supabase } from '../../lib/supabase'
import useGoogleSignInAvailability, { startTennisGoogleSignIn } from '../../hooks/useGoogleSignInAvailability'

const MONTHS = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
]

interface FormStatus {
  type: 'success' | 'error'
  message: string
}

type RegisterStep = 1 | 2
type RegistrationStage = RegisterStep | 3
const VERIFICATION_RESEND_DELAY_MS = 60_000
const VERIFICATION_STATE_MAX_AGE_MS = 24 * 60 * 60 * 1000

interface PendingVerification {
  email: string
  createdAt: number
  availableAt: number
}

function readPendingVerification(state: unknown): PendingVerification | null {
  const pending = (state as { pendingVerification?: PendingVerification } | null)?.pendingVerification
  if (!pending || typeof pending.email !== 'string' || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(pending.email)) return null
  if (!Number.isFinite(pending.createdAt) || !Number.isFinite(pending.availableAt)) return null
  const now = Date.now()
  if (pending.createdAt > now || now - pending.createdAt > VERIFICATION_STATE_MAX_AGE_MS) return null
  return pending
}

const REGISTER_STEPS: Array<{ id: RegistrationStage; title: string; subtitle: string }> = [
  { id: 1, title: 'Account', subtitle: 'Username & email' },
  { id: 2, title: 'Security', subtitle: 'Your password' },
  { id: 3, title: 'Verification', subtitle: 'Confirm your email' },
]

export default function RegisterPage() {
  const navigate = useNavigate()
  const location = useLocation()
  const [restoredVerification] = useState(() => readPendingVerification(location.state))
  const googleAvailable = useGoogleSignInAvailability()
  const [searchParams] = useSearchParams()
  const [username, setUsername] = useState('')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [confirmPassword, setConfirmPassword] = useState('')
  const [month, setMonth] = useState('')
  const [day, setDay] = useState('')
  const [year, setYear] = useState('')
  const [showPassword, setShowPassword] = useState(false)
  const [showConfirmPassword, setShowConfirmPassword] = useState(false)
  const [submitted, setSubmitted] = useState(false)
  const [loading, setLoading] = useState(false)
  const [googleLoading, setGoogleLoading] = useState(false)
  const [confirmOpen, setConfirmOpen] = useState(false)
  const [status, setStatus] = useState<FormStatus | null>(null)
  const [registrationComplete, setRegistrationComplete] = useState(Boolean(restoredVerification))
  const [verificationEmail, setVerificationEmail] = useState(restoredVerification?.email ?? '')
  const [resendAvailableAt, setResendAvailableAt] = useState(restoredVerification?.availableAt ?? 0)
  const [verificationCreatedAt, setVerificationCreatedAt] = useState(restoredVerification?.createdAt ?? 0)
  const [inviteEmail, setInviteEmail] = useState<string | null>(null)
  const [inviteBonusCoins, setInviteBonusCoins] = useState<number | null>(null)
  const [inviteLoading, setInviteLoading] = useState(false)
  const [registerStep, setRegisterStep] = useState<RegisterStep>(1)
  const [attemptedStep, setAttemptedStep] = useState<RegisterStep | null>(null)

  const inviteToken = searchParams.get('invite')?.trim() ?? ''
  const registrationStage: RegistrationStage = registrationComplete ? 3 : registerStep
  const showGoogleOption = registerStep === 1 && googleAvailable && !inviteToken && !getStoredReferralCode()

  useEffect(() => {
    let active = true

    async function loadInvite() {
      if (!inviteToken) return

      setInviteLoading(true)
      const { data, error } = await supabase.rpc('get_registration_invite_v1', {
        p_token: inviteToken,
      })

      if (!active) return
      setInviteLoading(false)

      if (error) {
        setStatus({
          type: 'error',
          message: 'This registration invitation could not be validated.',
        })
        return
      }

      const row = Array.isArray(data) ? data[0] : null
      const invitedEmail = typeof row?.email === 'string' ? row.email.trim().toLowerCase() : ''
      const bonusCoins = Number(row?.bonus_coins ?? 0)

      if (!invitedEmail) {
        setStatus({
          type: 'error',
          message: 'This registration invitation is invalid or has expired.',
        })
        return
      }

      setInviteEmail(invitedEmail)
      setInviteBonusCoins(Number.isFinite(bonusCoins) ? bonusCoins : 0)
      setEmail(invitedEmail)
      setStatus(null)
    }

    void loadInvite()
    return () => {
      active = false
    }
  }, [inviteToken])

  const currentYear = new Date().getFullYear()
  const usernameValid = /^[A-Za-z0-9_.-]{3,24}$/.test(username.trim())
  const emailValid = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())
  const passwordChecks = {
    length: password.length >= 8,
    letter: /[A-Za-z]/.test(password),
    number: /\d/.test(password),
  }
  const passwordValid = passwordChecks.length && passwordChecks.letter && passwordChecks.number
  const confirmPasswordValid = confirmPassword.length > 0 && password === confirmPassword
  const yearProvided = year.trim().length > 0
  const yearValid = !yearProvided || (/^\d{4}$/.test(year) && Number(year) >= 1900 && Number(year) <= currentYear)

  const availableDays = useMemo(() => createAvailableDays(month, year), [month, year])
  const birthdayDate = month && day && yearProvided && yearValid
    ? new Date(Number(year), Number(month) - 1, Number(day), 12, 0, 0, 0)
    : null
  const birthdayNotFuture = !yearProvided || (birthdayDate ? birthdayDate.getTime() <= Date.now() : false)
  const birthdayProvided = month.length > 0 || day.length > 0 || yearProvided
  const birthdayComplete = month.length > 0 && day.length > 0
  const birthdayValid = !birthdayProvided || (
    birthdayComplete && Number(day) <= availableDays.length
    && yearValid && birthdayNotFuture
  )

  const accountStepValid = usernameValid && emailValid
  const securityStepValid = passwordValid && confirmPasswordValid
  const formValid = accountStepValid && securityStepValid && birthdayValid

  function clearStatus() {
    if (status) setStatus(null)
  }

  function goToNextRegistrationStep() {
    setAttemptedStep(registerStep)
    setStatus(null)

    if (registerStep === 1 && !accountStepValid) return
    if (registerStep === 2 && !securityStepValid) return
    if (registerStep >= 2) return

    setAttemptedStep(null)
    setRegisterStep(2)
  }

  function goToPreviousRegistrationStep() {
    if (registerStep <= 1 || loading) return
    setAttemptedStep(null)
    setStatus(null)
    setRegisterStep((registerStep - 1) as RegisterStep)
  }

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setSubmitted(true)
    setAttemptedStep(2)
    setStatus(null)

    if (!formValid || loading) return
    if (birthdayProvided) {
      setConfirmOpen(true)
    } else {
      void createAccount()
    }
  }

  async function createAccount() {
    if (!formValid || loading) return

    const normalizedEmail = email.trim().toLowerCase()
    const referralCode = getStoredReferralCode()
    const referralBrowserHash = referralCode ? await getReferralBrowserHash() : null
    const birthdayTimezone = Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC'

    setLoading(true)
    const { data, error } = await supabase.auth.signUp({
      email: normalizedEmail,
      password,
      options: {
        emailRedirectTo: `${window.location.origin}/create-player`,
        data: {
          username: username.trim(),
          birthday_month: birthdayComplete ? Number(month) : null,
          birthday_day: birthdayComplete ? Number(day) : null,
          birthday_year: birthdayComplete && yearProvided ? Number(year) : null,
          birthday_timezone: birthdayTimezone,
          ...(referralCode ? { referral_code: referralCode, referral_browser_hash: referralBrowserHash } : {}),
          ...(inviteToken ? { registration_invite_token: inviteToken } : {}),
        },
      },
    })
    setLoading(false)

    if (error) {
      setConfirmOpen(false)
      setStatus({ type: 'error', message: mapSignupError(error.message) })
      return
    }

    if (referralCode) clearStoredReferralCode()

    if (data.session) {
      navigate('/create-player', { replace: true })
      return
    }

    setConfirmOpen(false)
    const createdAt = Date.now()
    const availableAt = createdAt + VERIFICATION_RESEND_DELAY_MS
    setVerificationEmail(normalizedEmail)
    setVerificationCreatedAt(createdAt)
    setResendAvailableAt(availableAt)
    navigate({ pathname: location.pathname, search: location.search }, { replace: true, state: { pendingVerification: { email: normalizedEmail, createdAt, availableAt } } })
    setPassword('')
    setConfirmPassword('')
    setStatus(null)
    setRegistrationComplete(true)
  }

  function persistResendDeadline(availableAt: number) {
    setResendAvailableAt(availableAt)
    navigate({ pathname: location.pathname, search: location.search }, { replace: true, state: { pendingVerification: { email: verificationEmail, createdAt: verificationCreatedAt, availableAt } } })
  }

  function startNewRegistration() {
    navigate({ pathname: location.pathname, search: location.search }, { replace: true, state: null })
    setRegistrationComplete(false)
    setVerificationEmail('')
    setVerificationCreatedAt(0)
    setResendAvailableAt(0)
    setUsername('')
    setEmail(inviteEmail ?? '')
    setPassword('')
    setConfirmPassword('')
    setDay('')
    setMonth('')
    setYear('')
    setSubmitted(false)
    setAttemptedStep(null)
    setStatus(null)
    setRegisterStep(1)
  }

  async function handleGoogleRegister() {
    // Referral and invitation signups stay on the explicit email form until
    // their attribution can be safely carried through the OAuth round-trip.
    if (!googleAvailable || googleLoading || loading || inviteToken || getStoredReferralCode()) return
    setGoogleLoading(true)
    setStatus(null)
    try {
      await startTennisGoogleSignIn()
    } catch (error) {
      setStatus({ type: 'error', message: error instanceof Error ? error.message : 'Google Sign-In is unavailable.' })
      setGoogleLoading(false)
    }
  }

  return (
    <div className="tlg-auth-page tlg-auth-register-page tlg-auth-page-v2">
      <AuthBackground />

      <header className="tlg-auth-topbar">
        <Link to="/" className="tlg-brand" aria-label="Tennis Legacy homepage">
          <span className="tlg-brand-mark" aria-hidden="true" />
          <span className="tlg-brand-copy">
            <strong className="tlg-brand-name">Tennis Legacy</strong>
            <span className="tlg-brand-subtitle">Rise to Glory</span>
          </span>
        </Link>
        <Link to="/" className="tlg-auth-home-link"><ArrowLeft size={16} /> Home</Link>
      </header>

      <main className="tlg-auth-main tlg-auth-register-main">
        <section className="tlg-auth-showcase tlg-auth-showcase-compact">
          <div className="tlg-auth-showcase-content">
            <span className="tlg-auth-eyebrow">Free to play</span>
            <h1>Start your <strong>tennis legacy.</strong></h1>
            <p>Create your player, build your career and compete for glory. Your journey starts here.</p>
            <div className="tlg-register-journey" aria-label="Your next steps">
              <span><UserRound size={18} /> Create your account</span>
              <span><ShieldCheck size={18} /> Verify your email if needed</span>
              <span><Check size={18} /> Create your tennis player</span>
            </div>
          </div>
        </section>

        <section className="tlg-auth-form-column">
          <div className="tlg-auth-card tlg-auth-register-card">
            <div className="tlg-auth-card-heading">
              <span className="tlg-auth-card-icon">{registrationComplete ? <Mail size={21} /> : registerStep === 2 ? <LockKeyhole size={21} /> : <UserRound size={21} />}</span>
              <div><h2>{registrationComplete ? 'Check your email' : registerStep === 2 ? 'Secure your account' : 'Create your free account'}</h2></div>
            </div>

            <p className="tlg-auth-card-description">{registrationComplete ? 'One last step before your tennis career begins.' : registerStep === 2 ? 'Choose a password to protect your account.' : showGoogleOption ? 'Choose Google or email to get started.' : 'Enter your details to get started.'}</p>

            <RegistrationProgress stage={registrationStage} />

            {registrationComplete ? (
              <VerificationPanel email={verificationEmail} initialAvailableAt={resendAvailableAt} onResendDeadline={persistResendDeadline} onStartNew={startNewRegistration} />
            ) : (
              <>
                {registerStep === 1 && googleAvailable && !inviteToken && !getStoredReferralCode() && (
                  <div className="tlg-google-oauth-option">
                    <button
                      type="button"
                      className="tlg-google-oauth-button"
                      onClick={() => void handleGoogleRegister()}
                      disabled={loading || googleLoading}
                    >
                      <svg aria-hidden="true" width="20" height="20" viewBox="0 0 48 48" focusable="false"><path fill="#4285F4" d="M43.6 24.5c0-1.4-.1-2.8-.4-4.1H24v7.8h11a9.4 9.4 0 0 1-4.1 6.2v5.1h6.6c3.9-3.6 6.1-8.8 6.1-15z"/><path fill="#34A853" d="M24 44c5.5 0 10.1-1.8 13.5-4.5l-6.6-5.1c-1.8 1.2-4.1 2-6.9 2-5.3 0-9.8-3.6-11.4-8.4H5.8v5.3A20 20 0 0 0 24 44z"/><path fill="#FBBC05" d="M12.6 28a12 12 0 0 1 0-8V14.7H5.8a20 20 0 0 0 0 18.6z"/><path fill="#EA4335" d="M24 11.6c3 0 5.7 1 7.8 3.1l5.9-5.9A19.3 19.3 0 0 0 24 4 20 20 0 0 0 5.8 14.7l6.8 5.3A12 12 0 0 1 24 11.6z"/></svg>
                      {googleLoading ? 'Connecting to Google…' : 'Continue with Google'}
                    </button>
                  </div>
                )}
                {showGoogleOption && <p className="tlg-auth-divider">Or continue with email</p>}

                <form className="tlg-auth-form tlg-auth-register-form tlg-auth-register-wizard" onSubmit={(event) => {
                  if (googleLoading || loading) {
                    event.preventDefault()
                    return
                  }
                  if (registerStep === 1) {
                    event.preventDefault()
                    goToNextRegistrationStep()
                  } else {
                    handleSubmit(event)
                  }
                }} noValidate>
                  <section className="tlg-register-wizard-stage">
                    <div className="tlg-register-wizard-stage-body">
                      {registerStep === 1 && (
                        <div className="tlg-register-step-content">
                          <div className="tlg-auth-form-grid">
                            <FormField
                              id="register-username"
                              label="Account username"
                              required
                              hint="3–24 characters. Your player name is chosen later."
                              error={attemptedStep === 1 && !usernameValid ? 'Enter a valid 3–24 character username.' : undefined}
                            >
                              <div className="tlg-input-shell">
                                <UserRound className="tlg-input-leading-icon" size={18} />
                                <input
                                  id="register-username"
                                  value={username}
                                  onChange={(event) => { setUsername(event.target.value); clearStatus() }}
                                  className={`tlg-input tlg-input-with-leading-icon ${attemptedStep === 1 && !usernameValid ? 'tlg-input-error' : ''}`}
                                  placeholder="Choose a username"
                                  autoComplete="username"
                                  maxLength={24}
                                />
                              </div>
                            </FormField>

                            <FormField
                              id="register-email"
                              label="Email address"
                              required
                              hint="One Tennis Legacy account per email address."
                              error={attemptedStep === 1 && !emailValid ? 'Enter a valid email address.' : undefined}
                            >
                              <div className="tlg-input-shell">
                                <Mail className="tlg-input-leading-icon" size={18} />
                                <input
                                  id="register-email"
                                  type="email"
                                  value={email}
                                  onChange={(event) => {
                                    if (inviteEmail) return
                                    setEmail(event.target.value)
                                    clearStatus()
                                  }}
                                  className={`tlg-input tlg-input-with-leading-icon ${attemptedStep === 1 && !emailValid ? 'tlg-input-error' : ''}`}
                                  placeholder="you@example.com"
                                  autoComplete="email"
                                  readOnly={Boolean(inviteEmail)}
                                  aria-readonly={Boolean(inviteEmail)}
                                />
                              </div>
                            </FormField>
                          </div>

                          {inviteToken && (
                            <div className="tlg-auth-status tlg-auth-status-success" role="status">
                              <ShieldCheck size={18} />
                              <span>
                                {inviteLoading
                                  ? 'Validating registration invitation…'
                                  : inviteEmail
                                    ? `Registration invitation confirmed. ${inviteBonusCoins ?? 0} Coins will be added automatically when the account is created.`
                                    : 'Registration invitation could not be validated.'}
                              </span>
                            </div>
                          )}
                        </div>
                      )}

                      {registerStep === 2 && (
                        <div className="tlg-register-step-content">
                          <div className="tlg-register-account-summary"><Mail size={16} /><span>{email.trim().toLowerCase()}</span></div>

                          <div className="tlg-auth-form-grid">
                            <FormField
                              id="register-password"
                              label="Password"
                              required
                              error={attemptedStep === 2 && !passwordValid ? 'Use at least 8 characters with a letter and number.' : undefined}
                            >
                              <div className="tlg-input-shell">
                                <LockKeyhole className="tlg-input-leading-icon" size={18} />
                                <input
                                  id="register-password"
                                  type={showPassword ? 'text' : 'password'}
                                  value={password}
                                  onChange={(event) => { setPassword(event.target.value); clearStatus() }}
                                  className={`tlg-input tlg-input-with-leading-icon tlg-input-with-action ${attemptedStep === 2 && !passwordValid ? 'tlg-input-error' : ''}`}
                                  placeholder="Create a password"
                                  autoComplete="new-password"
                                />
                                <button type="button" className="tlg-input-action" onClick={() => setShowPassword((value) => !value)} aria-label={showPassword ? 'Hide password' : 'Show password'}>
                                  {showPassword ? <EyeOff size={18} /> : <Eye size={18} />}
                                </button>
                              </div>
                            </FormField>

                            <FormField
                              id="register-confirm-password"
                              label="Confirm password"
                              required
                              error={attemptedStep === 2 && !confirmPasswordValid ? 'The passwords do not match.' : undefined}
                              success={confirmPasswordValid ? 'Passwords match.' : undefined}
                            >
                              <div className="tlg-input-shell">
                                <LockKeyhole className="tlg-input-leading-icon" size={18} />
                                <input
                                  id="register-confirm-password"
                                  type={showConfirmPassword ? 'text' : 'password'}
                                  value={confirmPassword}
                                  onChange={(event) => { setConfirmPassword(event.target.value); clearStatus() }}
                                  className={`tlg-input tlg-input-with-leading-icon tlg-input-with-action ${attemptedStep === 2 && !confirmPasswordValid ? 'tlg-input-error' : ''} ${confirmPasswordValid ? 'tlg-input-success' : ''}`}
                                  placeholder="Repeat your password"
                                  autoComplete="new-password"
                                />
                                <button type="button" className="tlg-input-action" onClick={() => setShowConfirmPassword((value) => !value)} aria-label={showConfirmPassword ? 'Hide password' : 'Show password'}>
                                  {showConfirmPassword ? <EyeOff size={18} /> : <Eye size={18} />}
                                </button>
                              </div>
                            </FormField>
                          </div>

                          <div className="tlg-password-requirements tlg-password-requirements-v2">
                            <PasswordRequirement passed={passwordChecks.length} text="At least 8 characters" />
                            <PasswordRequirement passed={passwordChecks.letter} text="At least one letter" />
                            <PasswordRequirement passed={passwordChecks.number} text="At least one number" />
                          </div>

                          {submitted && !birthdayValid && (
                            <p role="alert" className="tlg-auth-status tlg-auth-status-information">
                              Please provide both a valid birth month and day, or clear all birthday fields to skip the gift.
                            </p>
                          )}
                          <details className="tlg-register-optional-details">
                            <summary>Birthday gift (optional) · 20 Coins annually</summary>
                        <div className="tlg-register-birthday-optional">
                          <p className="tlg-register-step-intro">
                            Add your birthday only if you want to qualify for the annual 20-Coin Birthday Gift. Your birth year is optional. No date means no birthday reward.
                          </p>

                          <div className="tlg-auth-form-grid tlg-birthday-form-grid">
                            <FormField id="birth-day" label="Day (optional)">
                              <select
                                id="birth-day"
                                value={day}
                                onChange={(event) => { setDay(event.target.value); clearStatus() }}
                                className={`tlg-input ${submitted && !birthdayValid ? 'tlg-input-error' : ''}`}
                              >
                                <option value="">Day</option>
                                {availableDays.map((value) => <option key={value} value={String(value)}>{value}</option>)}
                              </select>
                            </FormField>

                            <FormField
                              id="birth-month"
                              label="Month (optional)"
                              error={submitted && !birthdayValid ? 'Enter both month and day, or leave all birthday fields blank.' : undefined}
                            >
                              <select
                                id="birth-month"
                                value={month}
                                onChange={(event) => {
                                  const value = event.target.value
                                  setMonth(value)
                                  if (day && Number(day) > createAvailableDays(value, year).length) setDay('')
                                  clearStatus()
                                }}
                                className={`tlg-input ${submitted && !birthdayValid ? 'tlg-input-error' : ''}`}
                              >
                                <option value="">Month</option>
                                {MONTHS.map((label, index) => <option key={label} value={String(index + 1)}>{label}</option>)}
                              </select>
                            </FormField>

                            <FormField
                              id="birth-year"
                              label="Year (optional)"
                              error={submitted && !yearValid ? 'Enter a valid year or leave this field blank.' : undefined}
                            >
                              <input
                                id="birth-year"
                                value={year}
                                onChange={(event) => {
                                  const value = event.target.value.replace(/\D/g, '').slice(0, 4)
                                  setYear(value)
                                  if (day && Number(day) > createAvailableDays(month, value).length) setDay('')
                                  clearStatus()
                                }}
                                className={`tlg-input ${submitted && !yearValid ? 'tlg-input-error' : ''}`}
                                placeholder="Year"
                                inputMode="numeric"
                                autoComplete="bday-year"
                              />
                            </FormField>
                          </div>

                          <p className="tlg-birthday-registration-note">
                            This information belongs to your account, not your fictional tennis player. If you skip it, no birthday reward is granted. If supplied, your birthday cannot be changed after registration.
                          </p>


                        </div>
                          </details>
                        </div>
                      )}

                    </div>

                    {status && (
                      <div className={`tlg-auth-status tlg-register-feedback ${status.type === 'success' ? 'tlg-auth-status-success' : 'tlg-auth-status-information'}`} role={status.type === 'error' ? 'alert' : 'status'}>
                        <ShieldCheck size={18} />
                        <span>{status.message}</span>
                      </div>
                    )}
                    <footer className={`tlg-register-wizard-nav ${registerStep === 1 ? 'tlg-register-wizard-nav-first' : ''}`}>
                      <div>
                        {registerStep > 1 && (
                          <AppButton type="button" variant="secondary" size="large" onClick={goToPreviousRegistrationStep} disabled={loading || googleLoading}>
                            Back
                          </AppButton>
                        )}
                      </div>

                      {registerStep < 2 ? (
                        <AppButton
                          type="submit"
                          variant="primary"
                          size="large"
                          disabled={googleLoading}
                          rightIcon={<ArrowRight size={18} />}
                        >
                          Continue
                        </AppButton>
                      ) : (
                        <AppButton
                          type="submit"
                          variant="primary"
                          size="large"
                          loading={loading}
                          disabled={loading || googleLoading}
                          rightIcon={<ArrowRight size={18} />}
                        >
                          {loading ? 'Creating account…' : 'Create Account'}
                        </AppButton>
                      )}
                    </footer>
                  </section>
                </form>


                <p className="tlg-register-signin">Already have an account? <Link to="/login">Sign in <ArrowRight size={15} /></Link></p>
              </>
            )}
            <p className="tlg-auth-supabase-note"><ShieldCheck size={15} /> Free registration. No payment details required.</p>
          </div>
        </section>
      </main>

      <footer className="tlg-auth-footer"><span>Tennis Legacy: Rise to Glory</span><span>Account → Verify → Player</span></footer>

      <GameConfirmDialog
        open={confirmOpen}
        eyebrow="Permanent account information"
        title={birthdayComplete ? "Confirm your account birthday" : "Confirm registration without a birthday"}
        message={birthdayComplete ? (
          <span>
            You entered <strong>{day} {MONTHS[Math.max(0, Number(month) - 1)]}{yearProvided ? ` ${year}` : ''}</strong>.
            {' '}Your account birthday cannot be changed after registration.
          </span>
        ) : (
          <span>You chose not to provide a birthday. You can create an account without one, but you will not receive annual birthday coin rewards.</span>
        )}
        detail={birthdayComplete
          ? "Please correct it now if anything is wrong. The annual 20-Coin Birthday Gift uses the month and day."
          : "Your account and tennis player can still use the game normally."}
        confirmLabel="Confirm & Create Account"
        cancelLabel="Go back and edit"
        busy={loading}
        tone="warning"
        onConfirm={createAccount}
        onCancel={() => setConfirmOpen(false)}
      />
    </div>
  )
}


function RegistrationProgress({ stage }: { stage: RegistrationStage }) {
  return (
    <ol className="tlg-register-stepper" aria-label={`Registration progress: Step ${stage} of 3`}>
      {REGISTER_STEPS.map((item) => {
        const active = item.id === stage
        const complete = item.id < stage
        return (
          <li key={item.id} className={`tlg-register-step ${active ? 'active' : ''} ${complete ? 'complete' : ''}`} aria-current={active ? 'step' : undefined}>
            <span className="tlg-register-step-number">{complete ? <Check size={14} /> : item.id}</span>
            <span className="tlg-register-step-copy">
              <strong>{item.title}</strong>
              <small>{item.subtitle}</small>
            </span>
          </li>
        )
      })}
    </ol>
  )
}

function VerificationPanel({ email, initialAvailableAt, onResendDeadline, onStartNew }: { email: string; initialAvailableAt: number; onResendDeadline: (availableAt: number) => void; onStartNew: () => void }) {
  const [availableAt, setAvailableAt] = useState(initialAvailableAt)
  const [now, setNow] = useState(Date.now)
  const [sending, setSending] = useState(false)
  const [feedback, setFeedback] = useState<FormStatus | null>(null)
  const inFlight = useRef(false)
  const secondsLeft = Math.max(0, Math.ceil((availableAt - now) / 1000))

  useEffect(() => {
    if (secondsLeft === 0) return
    const timer = window.setInterval(() => setNow(Date.now()), 250)
    return () => window.clearInterval(timer)
  }, [secondsLeft === 0])

  async function resendVerification() {
    if (!email || inFlight.current || Date.now() < availableAt) return
    inFlight.current = true
    setSending(true)
    setFeedback(null)
    const deadline = Date.now() + VERIFICATION_RESEND_DELAY_MS
    setAvailableAt(deadline)
    setNow(Date.now())
    onResendDeadline(deadline)
    try {
      const { error } = await supabase.auth.resend({
        type: 'signup',
        email,
        options: { emailRedirectTo: `${window.location.origin}/create-player` },
      })
      if (error) {
        const rateLimited = error.status === 429 || /rate|too many|seconds/i.test(error.message)
        setFeedback({
          type: 'error',
          message: rateLimited
            ? 'Too many requests. Please wait before trying again.'
            : 'We could not resend the email. Please try again or sign in if you have already verified your account.',
        })
        return
      }
      setFeedback({ type: 'success', message: 'Verification email requested again. Check your inbox and spam folder.' })
    } catch {
      setFeedback({ type: 'error', message: 'Connection interrupted. Please try again when the countdown ends.' })
    } finally {
      inFlight.current = false
      setSending(false)
    }
  }

  return (
    <section className="tlg-register-verification" aria-label="Email verification">
      <div className="tlg-register-verification-address">
        <Mail size={21} aria-hidden="true" />
        <div><span>Verification email</span><strong>{email}</strong></div>
      </div>
      <p>Open the confirmation link in your inbox to activate your account and create your tennis player.</p>
      <div className="tlg-register-verification-help">
        <h3>Didn't receive the email?</h3>
        <p>Check your spam or junk folder. If it is not there, request a new verification email below.</p>
        <AppButton type="button" variant="primary" size="large" fullWidth
          loading={sending} disabled={sending || secondsLeft > 0 || !email}
          leftIcon={<RefreshCw size={17} />} onClick={() => void resendVerification()}>
          {sending ? 'Requesting email…' : secondsLeft > 0 ? `Resend in ${secondsLeft}s` : 'Resend verification email'}
        </AppButton>
        {feedback && (
          <div className={`tlg-auth-status tlg-register-feedback ${feedback.type === 'success' ? 'tlg-auth-status-success' : 'tlg-auth-status-information'}`} role={feedback.type === 'error' ? 'alert' : 'status'}>
            <span>{feedback.message}</span>
          </div>
        )}
      </div>
      <Link to="/login" className="tlg-register-verified-link">Already verified? Sign in <ArrowRight size={17} /></Link>
      <button type="button" className="tlg-register-restart" onClick={onStartNew} disabled={sending}>Wrong email address? Start a new registration</button>
      <div className="tlg-register-verification-next"><Check size={18} /><span>Next: Create your tennis player and start your career.</span></div>
    </section>
  )
}

function mapSignupError(message: string) {
  const normalized = message.toLowerCase()
  if (normalized.includes('weak') || normalized.includes('easy to guess') || normalized.includes('pwned') || normalized.includes('leaked')) {
    return 'That password appears in known password-leak data or is too easy to guess. Choose a different, unique password.'
  }
  if (normalized.includes('already') || normalized.includes('duplicate') || normalized.includes('registered')) {
    return 'An account already exists with this email address or username. Sign in if this email belongs to you, or use another available username.'
  }
  if (normalized.includes('database error')) {
    return 'That username or email address is already unavailable. Choose another username or sign in if you already have an account.'
  }
  if (normalized.includes('rate') || normalized.includes('too many')) {
    return 'Too many registration attempts were made. Wait a moment and try again.'
  }
  return 'We could not create your account. Review the information and try again.'
}

function createAvailableDays(month: string, year: string) {
  const monthNumber = Number(month)
  if (!monthNumber) return Array.from({ length: 31 }, (_, index) => index + 1)
  if ([4, 6, 9, 11].includes(monthNumber)) return Array.from({ length: 30 }, (_, index) => index + 1)
  if (monthNumber === 2) {
    const length = year.length === 4 && !isLeapYear(Number(year)) ? 28 : 29
    return Array.from({ length }, (_, index) => index + 1)
  }
  return Array.from({ length: 31 }, (_, index) => index + 1)
}

function isLeapYear(year: number) {
  return year % 400 === 0 || (year % 4 === 0 && year % 100 !== 0)
}

function PasswordRequirement({ passed, text }: { passed: boolean; text: string }) {
  return (
    <span
      style={{
        display: 'inline-flex',
        alignItems: 'center',
        gap: '5px',
        flex: '0 0 auto',
        whiteSpace: 'nowrap',
        padding: 0,
        margin: 0,
        border: 0,
        borderRadius: 0,
        background: 'transparent',
        boxShadow: 'none',
        color: passed ? '#74c9ff' : '#7894aa',
        fontSize: '12px',
        fontWeight: 600,
      }}
    >
      <Check size={13} />
      {text}
    </span>
  )
}

function AuthBackground() {
  return <div className="tlg-auth-background" aria-hidden="true"><div className="tlg-auth-background-grid" /><div className="tlg-auth-background-glow-one" /><div className="tlg-auth-background-glow-two" /><div className="tlg-auth-background-court" /></div>
}
