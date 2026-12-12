package com.airship.designsystem

import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration
import java.util.Locale

object AirShipLocalization {
    @Volatile
    private var overrideLocaleForTesting: Locale? = null

    fun setLocaleForTesting(locale: Locale?) {
        overrideLocaleForTesting = locale
    }

    fun activeLocale(systemLocale: Locale = Locale.getDefault()): Locale =
        overrideLocaleForTesting ?: systemLocale

    fun isSpanish(locale: Locale = activeLocale()): Boolean =
        locale.language.equals("es", ignoreCase = true)

    fun string(english: String, locale: Locale = activeLocale()): String {
        if (!isSpanish(locale)) return english
        return spanishTranslations[english] ?: english
    }

    fun format(englishFormat: String, vararg args: Any, locale: Locale = activeLocale()): String {
        val template = string(englishFormat, locale)
        return String.format(locale, template, *args)
    }

    internal val spanishTranslations: Map<String, String> = mapOf(
        // Navigation & Transfer Modes
        "Transfer" to "Transferir",
        "Social" to "Social",
        "Settings" to "Ajustes",
        "Send" to "Enviar",
        "Receive" to "Recibir",

        // Appearance
        "Auto" to "Auto",
        "Light" to "Claro",
        "Dark" to "Oscuro",
        "Appearance" to "Apariencia",
        "Language" to "Idioma",

        // Home
        "Your Identity" to "Tu identidad",

        // Send
        "Create your package" to "Crea tu paquete",
        "Photos" to "Fotos",
        "Camera" to "Cámara",
        "Files" to "Archivos",
        "Text" to "Texto",
        "No files selected" to "No hay archivos seleccionados",
        "Send 1 Item" to "Enviar 1 elemento",
        "Send %d Items" to "Enviar %d elementos",
        "Send Package" to "Enviar paquete",
        "Remove" to "Eliminar",
        "Cancel" to "Cancelar",
        "Add Text" to "Añadir texto",
        "Type or paste text to share..." to "Escribe o pega texto para compartir...",
        "Paste" to "Pegar",

        // Select Recipient / Nearby Peer Selector
        "Select Recipient" to "Seleccionar destinatario",
        "Back" to "Atrás",
        "Refresh peers" to "Actualizar dispositivos",
        "Ready to send 1 item" to "Listo para enviar 1 elemento",
        "Ready to send %d items" to "Listo para enviar %d elementos",
        "Radar View" to "Vista radar",
        "Scan Again" to "Escanear de nuevo",
        "Scanning..." to "Escaneando...",
        "No nearby users found" to "No se encontraron usuarios cercanos",
        "Make sure recipients are on the same Wi-Fi network." to "Asegúrate de que los destinatarios estén en la misma red Wi-Fi.",
        "Searching for nearby users..." to "Buscando usuarios cercanos...",
        "Tap a nearby user to send" to "Toca un usuario cercano para enviar",
        "Connecting to recipient..." to "Conectando con el destinatario...",
        "Waiting for recipient approval..." to "Esperando aprobación del destinatario...",
        "Sending package (%d%%)..." to "Enviando paquete (%d%%)...",
        "Finishing transfer..." to "Finalizando transferencia...",
        "Sending package..." to "Enviando paquete...",
        "Cancel Transfer" to "Cancelar transferencia",
        "Package Sent!" to "¡Paquete enviado!",
        "Done" to "Listo",
        "Send Again" to "Enviar de nuevo",
        "Transfer Rejected" to "Transferencia rechazada",
        "Transfer Error" to "Error de transferencia",
        "OK" to "Aceptar",

        // Receive
        "Refresh" to "Actualizar",
        "Searching..." to "Buscando...",
        "Copy" to "Copiar",
        "Copied" to "Copiado",
        "Your device:" to "Tu dispositivo:",
        "Make sure devices are on the same Wi-Fi network." to "Asegúrate de que los dispositivos estén en la misma red Wi-Fi.",
        "Waiting for your package..." to "Esperando tu paquete...",
        "Package Received!" to "¡Paquete recibido!",
        "From %s" to "De %s",
        "Download All" to "Descargar todo",
        "Decline" to "Rechazar",
        "All Items Saved!" to "¡Todos los elementos guardados!",
        "Saved to Downloads › AirShip" to "Guardado en Descargas › AirShip",
        "Transfer Cancelled" to "Transferencia cancelada",
        "Downloading package (%d%%)..." to "Descargando paquete (%d%%)...",
        "Downloading package..." to "Descargando paquete...",
        "Downloading (%d%%)..." to "Descargando (%d%%)...",
        "Downloading items..." to "Descargando elementos...",
        "Auto-downloading from trusted peer..." to "Descargando automáticamente de un contacto de confianza...",

        // Trust List / Social
        "All" to "Todos",
        "Trusted" to "De confianza",
        "Nearby" to "Cercanos",
        "Search by USER_NAME_ID" to "Buscar por USER_NAME_ID",
        "Add User" to "Añadir usuario",
        "Remote USER_NAME_ID" to "USER_NAME_ID remoto",
        "Add User to Trust List" to "Añadir usuario a la lista de confianza",
        "Remove from Trust List?" to "¿Quitar de la lista de confianza?",
        "Add to Trust List?" to "¿Añadir a la lista de confianza?",
        "Add %s (%s) to your trust list?" to "¿Añadir a %s (%s) a tu lista de confianza?",
        "Incoming packages from %s (%s) will require manual approval." to "Los paquetes entrantes de %s (%s) requerirán aprobación manual.",
        "Incoming packages from %s (%s) will be downloaded automatically." to "Los paquetes entrantes de %s (%s) se descargarán automáticamente.",
        "Remove Trust" to "Quitar confianza",
        "Trust" to "Confiar",
        "You cannot add your own device to the trust list." to "No puedes añadir tu propio dispositivo a la lista de confianza.",
        "Your Social ID" to "Tu ID social",
        "Sign in to manage your Trust List" to "Inicia sesión para gestionar tu lista de confianza",
        "Sync trusted peers across your devices and allow automatic downloads from people you trust." to "Sincroniza contactos de confianza entre tus dispositivos y permite descargas automáticas de personas en las que confías.",
        "Sign In / Create Account" to "Iniciar sesión / Crear cuenta",
        "No trusted users yet" to "Aún no hay usuarios de confianza",
        "No matching users" to "No hay usuarios que coincidan",
        "Tap + to add a user by ID or wait for nearby peers." to "Toca + para añadir un usuario por ID o espera a dispositivos cercanos.",
        "Your Device" to "Tu dispositivo",

        // Auth & Forgot Password
        "Sign In" to "Iniciar sesión",
        "Create Account" to "Crear cuenta",
        "Username" to "Nombre de usuario",
        "Email" to "Correo electrónico",
        "Password" to "Contraseña",
        "Confirm Password" to "Confirmar contraseña",
        "Show password" to "Mostrar contraseña",
        "Hide password" to "Ocultar contraseña",
        "Forgot Password?" to "¿Olvidaste tu contraseña?",
        "At least 8 characters" to "Al menos 8 caracteres",
        "One uppercase letter (A-Z)" to "Una letra mayúscula (A-Z)",
        "One lowercase letter (a-z)" to "Una letra minúscula (a-z)",
        "One number (0-9)" to "Un número (0-9)",
        "One special character (!@#\$%^&*...)" to "Un carácter especial (!@#\$%^&*...)",
        "Enter your account email address and we'll send you a link to reset your password." to "Introduce el correo electrónico de tu cuenta y te enviaremos un enlace para restablecer tu contraseña.",
        "Send Reset Link" to "Enviar enlace de restablecimiento",
        "Close" to "Cerrar",
        "If an account exists for %s, a password reset link has been sent." to "Si existe una cuenta para %s, se ha enviado un enlace para restablecer la contraseña.",
        "Password reset email sent to %s." to "Correo de restablecimiento enviado a %s.",
        "Password reset email sent to %s" to "Correo de restablecimiento enviado a %s",

        // Auth Errors
        "Please enter your email address." to "Por favor, introduce tu correo electrónico.",
        "Please enter a valid email address." to "Por favor, introduce un correo electrónico válido.",
        "Please enter a password." to "Por favor, introduce una contraseña.",
        "Password must be at least %d characters." to "La contraseña debe tener al menos %d caracteres.",
        "Password cannot exceed %d characters." to "La contraseña no puede superar los %d caracteres.",
        "Password must include at least one uppercase letter." to "La contraseña debe incluir al menos una letra mayúscula.",
        "Password must include at least one lowercase letter." to "La contraseña debe incluir al menos una letra minúscula.",
        "Password must include at least one number." to "La contraseña debe incluir al menos un número.",
        "Password must include at least one special character." to "La contraseña debe incluir al menos un carácter especial.",
        "Passwords do not match." to "Las contraseñas no coinciden.",
        "Please enter a username." to "Por favor, introduce un nombre de usuario.",
        "Username must be at least %d characters." to "El nombre de usuario debe tener al menos %d caracteres.",
        "Username cannot exceed %d characters." to "El nombre de usuario no puede superar los %d caracteres.",
        "Invalid email or password." to "Correo electrónico o contraseña incorrectos.",
        "No account found with this email address." to "No se encontró ninguna cuenta con este correo electrónico.",
        "This email domain does not exist or cannot receive email." to "Este dominio de correo no existe o no puede recibir correos.",
        "An account with this email already exists." to "Ya existe una cuenta con este correo electrónico.",
        "Please sign in again before completing this action." to "Vuelve a iniciar sesión antes de completar esta acción.",
        "Too many attempts. Please wait a moment and try again." to "Demasiados intentos. Espera un momento e inténtalo de nuevo.",
        "Network unavailable. Check your connection and try again." to "Red no disponible. Comprueba tu conexión e inténtalo de nuevo.",
        "You must be signed in to perform this action." to "Debes iniciar sesión para realizar esta acción.",

        // Settings
        "User Settings" to "Ajustes de usuario",
        "Username, device name & local identity" to "Usuario, nombre del dispositivo e identidad local",
        "Permissions" to "Permisos",
        "Camera, files & local network" to "Cámara, archivos y red local",
        "Camera, files, local network & language" to "Cámara, archivos, red local e idioma",
        "Choose AirShip's display language in system Settings." to "Elige el idioma de AirShip en los ajustes del sistema.",
        "Choose Avatar Emoji" to "Elegir emoji de avatar",
        "Tap avatar to customize" to "Toca el avatar para personalizar",
        "Save" to "Guardar",
        "Device Name" to "Nombre del dispositivo",
        "e.g. Pixel 9" to "p. ej. Pixel 9",
        "Shown to nearby peers in AirShip." to "Visible para dispositivos cercanos en AirShip.",
        "AirShip Account" to "Cuenta de AirShip",
        "Reset Password" to "Restablecer contraseña",
        "Sign Out" to "Cerrar sesión",
        "Sign in to sync your Trust List and authorize automatic downloads across your devices." to "Inicia sesión para sincronizar tu lista de confianza y autorizar descargas automáticas entre tus dispositivos.",
        "Current Password" to "Contraseña actual",
        "New Password" to "Nueva contraseña",
        "Confirm New Password" to "Confirmar nueva contraseña",
        "Forgot current password? Send reset email" to "¿Olvidaste tu contraseña actual? Enviar correo de restablecimiento",
        "Update" to "Actualizar",
        "Delete Account" to "Eliminar cuenta",
        "Delete Account?" to "¿Eliminar cuenta?",
        "Enter your password to permanently delete your AirShip account and unregister all devices." to "Introduce tu contraseña para eliminar permanentemente tu cuenta de AirShip y desvincular todos los dispositivos.",
        "Delete" to "Eliminar",
        "Delete Local Account" to "Eliminar cuenta local",
        "Delete Local Account?" to "¿Eliminar cuenta local?",
        "This clears your local username and emoji and regenerates your device identity." to "Esto borra tu nombre de usuario y emoji locales y regenera la identidad de tu dispositivo.",
        "Photos & Files" to "Fotos y archivos",
        "Local Network Discovery" to "Descubrimiento en red local",
        "Allowed" to "Permitido",
        "Not Set" to "Sin configurar",
        "Denied" to "Denegado",
        "Unavailable" to "No disponible",
        "Allow" to "Permitir",
        "Capture photos directly into your AirShip package." to "Captura fotos directamente en tu paquete de AirShip.",
        "Access photos, videos, and files to share with nearby peers." to "Accede a fotos, vídeos y archivos para compartir con dispositivos cercanos.",
        "Open %s" to "Abrir %s",
        "Interface Status" to "Estado de la interfaz",
        "Save Location" to "Ubicación de guardado",
        "Certificate Fingerprint" to "Huella del certificado",
        "Restart Local Network" to "Reiniciar red local",
        "Reset Identity Certificate" to "Restablecer certificado de identidad",
        "Reset Identity Certificate?" to "¿Restablecer certificado de identidad?",
        "Reset" to "Restablecer",
        "Payload cannot be empty." to "El contenido no puede estar vacío.",
        "Peer '%s' is not reachable on Wi-Fi" to "El dispositivo '%s' no es accesible por Wi-Fi",
        "Transfer rejected: %s" to "Transferencia rechazada: %s",
        "Local network unavailable: %s" to "Red local no disponible: %s",
        "Transfer cancelled" to "Transferencia cancelada",
        "Integrity check failed for %s" to "Error de verificación de integridad para %s",
        "Invalid payload: %s" to "Contenido no válido: %s",
        "Your account was deleted on another device." to "Tu cuenta se eliminó en otro dispositivo.",
        "Signed out" to "Sesión cerrada",
        "Password updated" to "Contraseña actualizada",
        "Avatar updated" to "Avatar actualizado",
        "Device name saved" to "Nombre del dispositivo guardado",
        "Username saved" to "Nombre de usuario guardado",
        "Email saved" to "Correo guardado",
        "Local account cleared and identity regenerated" to "Cuenta local borrada e identidad regenerada",
        "Local network discovery restarted" to "Descubrimiento en red local reiniciado",
        "Identity certificate regenerated" to "Certificado de identidad regenerado",
        "Sign in to manage Trusted Users" to "Inicia sesión para gestionar usuarios de confianza",
        "Adding trusted peers and enabling automatic downloads requires an AirShip account. You can still send and receive manually without signing in." to "Añadir contactos de confianza y activar descargas automáticas requiere una cuenta de AirShip. Puedes seguir enviando y recibiendo manualmente sin iniciar sesión.",
        "Social ID copied to clipboard" to "ID social copiado al portapapeles",
        "%s added to trusted list" to "%s añadido a la lista de confianza",
        "%s removed from trusted list" to "%s quitado de la lista de confianza",
        "Shown alongside your name to nearby AirShip devices." to "Se muestra junto a tu nombre en dispositivos AirShip cercanos.",
        "Synced with your AirShip account. Device identity keys stay stored locally on this device." to "Sincronizado con tu cuenta de AirShip. Las claves de identidad permanecen almacenadas localmente en este dispositivo.",
        "Device identity keys stay stored locally on this device. LAN transfers never leave your Wi-Fi network." to "Las claves de identidad permanecen almacenadas localmente en este dispositivo. Las transferencias LAN nunca salen de tu red Wi-Fi.",
        "Peers that previously trusted this device will need to verify your new fingerprint." to "Los dispositivos que confiaban anteriormente en este dispositivo deberán verificar tu nueva huella.",
        "Account deleted" to "Cuenta eliminada"
    )
}

@Composable
fun localizedString(english: String): String {
    val configuration = LocalConfiguration.current
    val locale = configuration.locales.takeIf { !it.isEmpty }?.get(0) ?: Locale.getDefault()
    return AirShipLocalization.string(english, AirShipLocalization.activeLocale(locale))
}

@Composable
fun localizedFormat(englishFormat: String, vararg args: Any): String {
    val configuration = LocalConfiguration.current
    val locale = configuration.locales.takeIf { !it.isEmpty }?.get(0) ?: Locale.getDefault()
    return AirShipLocalization.format(englishFormat, *args, locale = AirShipLocalization.activeLocale(locale))
}
