import SwiftUI
import Combine

// MARK: - Localization Manager
class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()
    
    // Desteklenen diller
    static let supportedLanguages = ["tr", "en", "de", "fr", "es", "it", "pt", "ru", "ar"]
    
    @Published var language: String {
        didSet {
            UserDefaults.standard.set(language, forKey: "appLanguage")
        }
    }
    
    init() {
        // Kaydedilmiş dil varsa onu kullan, yoksa sistem dilini algıla
        if let savedLanguage = UserDefaults.standard.string(forKey: "appLanguage"), !savedLanguage.isEmpty {
            self.language = savedLanguage
        } else {
            // Sistem dilini algıla
            self.language = Self.detectSystemLanguage()
        }
    }
    
    /// Sistem dilini algılar, desteklenmiyorsa İngilizce döner
    static func detectSystemLanguage() -> String {
        let preferredLanguages = Locale.preferredLanguages
        
        for lang in preferredLanguages {
            // Dil kodunu al (ör: "tr-TR" -> "tr")
            let langCode = String(lang.prefix(2)).lowercased()
            if supportedLanguages.contains(langCode) {
                return langCode
            }
        }
        
        // Desteklenen dil bulunamadı, İngilizce kullan
        return "en"
    }
    
    let translations: [String: [String: String]] = [
        "login_title": ["tr": "Giriş Yap", "en": "Login", "de": "Anmelden", "fr": "Connexion", "es": "Acceso", "it": "Accesso", "pt": "Entrar", "ru": "Вход", "ar": "دخول"],
        "server_url": ["tr": "Sunucu URL (veya M3U Linki)", "en": "Server URL (or M3U Link)", "de": "Server-URL (oder M3U-Link)", "fr": "URL du serveur (ou lien M3U)", "es": "URL del servidor (o enlace M3U)", "it": "URL server (o link M3U)", "pt": "URL do servidor (ou link M3U)", "ru": "URL сервера (или ссылка M3U)", "ar": "رابط الخادم (أو رابط M3U)"],
        "server_url_hint": ["tr": "Örn: https://panel.ornek.com:8080", "en": "e.g. https://panel.example.com:8080", "de": "z. B. https://panel.beispiel.com:8080", "fr": "ex. https://panel.exemple.com:8080", "es": "Ej.: https://panel.ejemplo.com:8080", "it": "Es: https://panel.esempio.com:8080", "pt": "Ex.: https://panel.exemplo.com:8080", "ru": "Напр.: https://panel.example.com:8080", "ar": "مثال: https://panel.example.com:8080"],
        "player_name": ["tr": "Player Adı", "en": "Player Name", "de": "Player-Name", "fr": "Nom du lecteur", "es": "Nombre del reproductor", "it": "Nome del player", "pt": "Nome do player", "ru": "Имя плеера", "ar": "اسم المشغل"],
        "player_name_hint": ["tr": "Örn: Ev, Ofis", "en": "e.g. Home, Office", "de": "z. B. Zuhause, Büro", "fr": "ex. Maison, Bureau", "es": "Ej.: Casa, Oficina", "it": "Es: Casa, Ufficio", "pt": "Ex.: Casa, Escritório", "ru": "Напр.: Дом, Офис", "ar": "مثال: المنزل، المكتب"],
        "username": ["tr": "Kullanıcı Adı", "en": "Username", "de": "Benutzername", "fr": "Nom d'utilisateur", "es": "Usuario", "it": "Nome utente", "pt": "Usuário", "ru": "Имя пользователя", "ar": "اسم المستخدم"],
        "password": ["tr": "Şifre", "en": "Password", "de": "Passwort", "fr": "Mot de passe", "es": "Contraseña", "it": "Password", "pt": "Senha", "ru": "Пароль", "ar": "كلمة المرور"],
        "iptv_player": ["tr": "IPTV OYNATICI", "en": "IPTV PLAYER", "de": "IPTV-PLAYER", "fr": "LECTEUR IPTV", "es": "REPRODUCTOR IPTV", "it": "LETTORE IPTV", "pt": "REPRODUTOR IPTV", "ru": "IPTV-ПЛЕЕР", "ar": "مشغل IPTV"],
        "auto_login": ["tr": "Otomatik Giriş", "en": "Auto Login", "de": "Auto-Login", "fr": "Connexion automatique", "es": "Inicio automático", "it": "Accesso automatico", "pt": "Login automático", "ru": "Автовход", "ar": "تسجيل دخول تلقائي"],
        "saved_playlists": ["tr": "Kayıtlı Playlistler", "en": "Saved Playlists", "de": "Gespeicherte Playlists", "fr": "Playlists enregistrées", "es": "Listas guardadas", "it": "Playlist salvate", "pt": "Playlists salvas", "ru": "Сохраненные плейлисты", "ar": "قوائم التشغيل المحفوظة"],
        "remove": ["tr": "Sil", "en": "Remove", "de": "Entfernen", "fr": "Supprimer", "es": "Eliminar", "it": "Rimuovi", "pt": "Remover", "ru": "Удалить", "ar": "إزالة"],
        "connect": ["tr": "BAĞLAN", "en": "CONNECT", "de": "VERBINDEN", "fr": "CONNECTER", "es": "CONECTAR", "it": "CONNETTI", "pt": "CONECTAR", "ru": "ПОДКЛЮЧИТЬ", "ar": "اتصال"],
        "login_action": ["tr": "GİRİŞ YAP", "en": "SIGN IN", "de": "ANMELDEN", "fr": "SE CONNECTER", "es": "INICIAR SESIÓN", "it": "ACCEDI", "pt": "ENTRAR", "ru": "ВОЙТИ", "ar": "تسجيل الدخول"],
        "connecting": ["tr": "Bağlanıyor...", "en": "Connecting...", "de": "Verbindet...", "fr": "Connexion...", "es": "Conectando...", "it": "Connessione...", "pt": "Conectando...", "ru": "Подключение...", "ar": "جار الاتصال..."],
        "login_success": ["tr": "✅ GİRİŞ BAŞARILI!", "en": "✅ LOGIN SUCCESSFUL!", "de": "✅ ANMELDUNG ERFOLGREICH!", "fr": "✅ CONNEXION RÉUSSIE!", "es": "✅ ¡ACCESO EXITOSO!", "it": "✅ ACCESSO RIUSCITO!", "pt": "✅ LOGIN COM SUCESSO!", "ru": "✅ ВХОД ВЫПОЛНЕН!", "ar": "✅ تم الدخول بنجاح!"],
        "login_failed": ["tr": "❌ HATA: ", "en": "❌ ERROR: ", "de": "❌ FEHLER: ", "fr": "❌ ERREUR: ", "es": "❌ ERROR: ", "it": "❌ ERRORE: ", "pt": "❌ ERRO: ", "ru": "❌ ОШИБКА: ", "ar": "❌ خطأ: "],
        "live": ["tr": "Canlı", "en": "Live", "de": "Live", "fr": "Direct", "es": "En vivo", "it": "Live", "pt": "Ao vivo", "ru": "Прямой эфир", "ar": "مباشر"],
        "movies": ["tr": "Filmler", "en": "Movies", "de": "Filme", "fr": "Films", "es": "Películas", "it": "Film", "pt": "Filmes", "ru": "Фильмы", "ar": "أفلام"],
        "series": ["tr": "Diziler", "en": "Series", "de": "Serien", "fr": "Séries", "es": "Series", "it": "Serie TV", "pt": "Séries", "ru": "Сериалы", "ar": "مسلسلات"],
        "settings": ["tr": "Ayarlar", "en": "Settings", "de": "Einstellungen", "fr": "Paramètres", "es": "Ajustes", "it": "Impostazioni", "pt": "Configurações", "ru": "Настройки", "ar": "الإعدادات"],
        "categories": ["tr": "Kategoriler", "en": "Categories", "de": "Kategorien", "fr": "Catégories", "es": "Categorías", "it": "Categorie", "pt": "Categorias", "ru": "Категории", "ar": "الفئات"],
        "all": ["tr": "Tümü", "en": "All", "de": "Alle", "fr": "Tout", "es": "Todo", "it": "Tutti", "pt": "Tudo", "ru": "Все", "ar": "الكل"],
        "logout": ["tr": "Çıkış Yap", "en": "Logout", "de": "Abmelden", "fr": "Déconnexion", "es": "Cerrar sesión", "it": "Esci", "pt": "Sair", "ru": "Выйти", "ar": "تسجيل خروج"],
        "language": ["tr": "Dil", "en": "Language", "de": "Sprache", "fr": "Langue", "es": "Idioma", "it": "Lingua", "pt": "Idioma", "ru": "Язык", "ar": "اللغة"],
        "favorites": ["tr": "Favoriler", "en": "Favourites", "de": "Favoriten", "fr": "Favoris", "es": "Favoritos", "it": "Preferiti", "pt": "Favoritos", "ru": "Избранное", "ar": "المفضلة"],
        "history": ["tr": "Son İzlenenler", "en": "History", "de": "Verlauf", "fr": "Historique", "es": "Historial", "it": "Cronologia", "pt": "Histórico", "ru": "История", "ar": "السجل"],
        "buffer_size": ["tr": "Tampon Boyutu", "en": "Buffer Size", "de": "Puffergröße", "fr": "Taille du tampon", "es": "Tamaño de búfer", "it": "Dimensione buffer", "pt": "Tamanho do buffer", "ru": "Размер буфера", "ar": "حجم التخزين المؤقت"],
        "small": ["tr": "Küçük", "en": "Small", "de": "Klein", "fr": "Petit", "es": "Pequeño", "it": "Piccolo", "pt": "Pequeno", "ru": "Маленький", "ar": "صغير"],
        "medium": ["tr": "Orta", "en": "Medium", "de": "Mittel", "fr": "Moyen", "es": "Medio", "it": "Medio", "pt": "Médio", "ru": "Средний", "ar": "متوسط"],
        "large": ["tr": "Büyük", "en": "Large", "de": "Groß", "fr": "Grand", "es": "Grande", "it": "Grande", "pt": "Grande", "ru": "Большой", "ar": "كبير"],
        "no_epg": ["tr": "Program bilgisi yok", "en": "No EPG", "de": "Kein EPG", "fr": "Pas d'EPG", "es": "Sin EPG", "it": "Nessun EPG", "pt": "Sem EPG", "ru": "Нет EPG", "ar": "لا يوجد دليل برامج"],
        "now_playing": ["tr": "Şu an", "en": "Now", "de": "Jetzt", "fr": "Maintenant", "es": "Ahora", "it": "Ora", "pt": "Agora", "ru": "Сейчас", "ar": "الآن"],
        "next": ["tr": "Sonra", "en": "Next", "de": "Später", "fr": "Suivant", "es": "Siguiente", "it": "Dopo", "pt": "Próximo", "ru": "Далее", "ar": "التالي"],
        "version": ["tr": "Versiyon", "en": "Version", "de": "Version", "fr": "Version", "es": "Versión", "it": "Versione", "pt": "Versão", "ru": "Версия", "ar": "الإصدار"],
        "clear_history": ["tr": "Geçmişi Temizle", "en": "Clear History", "de": "Verlauf löschen", "fr": "Effacer l'historique", "es": "Borrar historial", "it": "Cancella cronologia", "pt": "Limpar histórico", "ru": "Очистить историю", "ar": "مسح السجل"],
        "channels": ["tr": "Kanallar", "en": "Channels", "de": "Kanäle", "fr": "Chaînes", "es": "Canales", "it": "Canali", "pt": "Canais", "ru": "Каналы", "ar": "قنوات"],
        "close": ["tr": "Kapat", "en": "Close", "de": "Schließen", "fr": "Fermer", "es": "Cerrar", "it": "Chiudi", "pt": "Fechar", "ru": "Закрыть", "ar": "إغلاق"],
        "search": ["tr": "Ara...", "en": "Search...", "de": "Suchen...", "fr": "Recherche...", "es": "Buscar...", "it": "Cerca...", "pt": "Buscar...", "ru": "Поиск...", "ar": "بحث..."],
        "play": ["tr": "Oynat", "en": "Play", "de": "Abspielen", "fr": "Lire", "es": "Reproducir", "it": "Riproduci", "pt": "Reproduzir", "ru": "Воспроизвести", "ar": "تشغيل"],
        "pause": ["tr": "Duraklat", "en": "Pause", "de": "Pause", "fr": "Pause", "es": "Pausa", "it": "Pausa", "pt": "Pausa", "ru": "Пауза", "ar": "إيقاف مؤقت"],
        "resume": ["tr": "Devam Et", "en": "Resume", "de": "Fortsetzen", "fr": "Reprendre", "es": "Reanudar", "it": "Riprendi", "pt": "Continuar", "ru": "Продолжить", "ar": "استئناف"],
        "start_over": ["tr": "Baştan Başla", "en": "Start Over", "de": "Neu starten", "fr": "Recommencer", "es": "Reiniciar", "it": "Ricomincia", "pt": "Reiniciar", "ru": "Начать сначала", "ar": "البدء من جديد"],
        "audio": ["tr": "Ses", "en": "Audio", "de": "Audio", "fr": "Audio", "es": "Audio", "it": "Audio", "pt": "Áudio", "ru": "Аудио", "ar": "صوت"],
        "subtitles": ["tr": "Altyazı", "en": "Subtitles", "de": "Untertitel", "fr": "Sous-titres", "es": "Subtítulos", "it": "Sottotitoli", "pt": "Legendas", "ru": "Субтитры", "ar": "ترجمة"],
        "off": ["tr": "Kapalı", "en": "Off", "de": "Aus", "fr": "Désactivé", "es": "Apagado", "it": "Disattivato", "pt": "Desligado", "ru": "Выкл", "ar": "إيقاف"],
        "clock_format": ["tr": "Saat Formatı", "en": "Clock Format", "de": "Zeitformat", "fr": "Format de l'heure", "es": "Formato de hora", "it": "Formato ora", "pt": "Formato de hora", "ru": "Формат времени", "ar": "تنسيق الوقت"],
        "hour": ["tr": "Saat", "en": "Hour", "de": "Stunde", "fr": "Heure", "es": "Hora", "it": "Ora", "pt": "Hora", "ru": "Час", "ar": "ساعة"],
        "buffer_desc": ["tr": "Yüksek değerler daha az kesinti sağlar", "en": "Higher values reduce buffering", "de": "Höhere Werte reduzieren Pufferung", "fr": "Des valeurs plus élevées réduisent la mise en mémoire tampon", "es": "Valores más altos reducen el almacenamiento en búfer", "it": "Valori più alti riducono il buffering", "pt": "Valores mais altos reduzem o buffering", "ru": "Высокие значения уменьшают буферизацию", "ar": "القيم الأعلى تقلل من التخزين المؤقت"],
        "brightness": ["tr": "Parlaklık", "en": "Brightness", "de": "Helligkeit", "fr": "Luminosité", "es": "Brillo", "it": "Luminosità", "pt": "Brilho", "ru": "Яркость", "ar": "السطوع"],
        "volume": ["tr": "Ses", "en": "Volume", "de": "Lautstärke", "fr": "Volume", "es": "Volumen", "it": "Volume", "pt": "Volume", "ru": "Громкость", "ar": "مستوى الصوت"],
        "loading": ["tr": "Yükleniyor...", "en": "Loading...", "de": "Wird geladen...", "fr": "Chargement...", "es": "Cargando...", "it": "Caricamento...", "pt": "Carregando...", "ru": "Загрузка...", "ar": "جار التحميل..."],
        "back": ["tr": "Geri", "en": "Back", "de": "Zurück", "fr": "Retour", "es": "Atrás", "it": "Indietro", "pt": "Voltar", "ru": "Назад", "ar": "رجوع"],
        "live_badge": ["tr": "CANLI", "en": "LIVE", "de": "LIVE", "fr": "DIRECT", "es": "EN VIVO", "it": "LIVE", "pt": "AO VIVO", "ru": "ПРЯМОЙ ЭФИР", "ar": "مباشر"],
        "live_broadcast": ["tr": "Canlı yayın", "en": "Live broadcast", "de": "Live-Übertragung", "fr": "Diffusion en direct", "es": "Transmisión en vivo", "it": "Trasmissione in diretta", "pt": "Transmissão ao vivo", "ru": "Прямой эфир", "ar": "بث مباشر"],
        "please_select_category": ["tr": "Lütfen sol menüden bir kategori seçiniz", "en": "Please select a category from the left menu", "de": "Bitte wählen Sie links eine Kategorie aus", "fr": "Veuillez sélectionner une catégorie dans le menu de gauche", "es": "Seleccione una categoría del menú izquierdo", "it": "Seleziona una categoria dal menu a sinistra", "pt": "Selecione uma categoria no menu à esquerda", "ru": "Выберите категорию в левом меню", "ar": "يرجى اختيار فئة من القائمة اليسرى"],
        "no_channels_found": ["tr": "Bu kategoride kanal bulunamadı", "en": "No channels found in this category", "de": "In dieser Kategorie wurden keine Kanäle gefunden", "fr": "Aucune chaîne trouvée dans cette catégorie", "es": "No se encontraron canales en esta categoría", "it": "Nessun canale trovato in questa categoria", "pt": "Nenhum canal encontrado nesta categoria", "ru": "В этой категории каналы не найдены", "ar": "لا توجد قنوات في هذه الفئة"],
        "no_content_found": ["tr": "İçerik bulunamadı", "en": "No content found", "de": "Kein Inhalt gefunden", "fr": "Aucun contenu trouvé", "es": "No se encontró contenido", "it": "Nessun contenuto trovato", "pt": "Nenhum conteúdo encontrado", "ru": "Контент не найден", "ar": "لم يتم العثور على محتوى"],
        "sort": ["tr": "Sırala", "en": "Sort", "de": "Sortieren", "fr": "Trier", "es": "Ordenar", "it": "Ordina", "pt": "Ordenar", "ru": "Сортировка", "ar": "ترتيب"],
        "sort_a_to_z": ["tr": "A-Z", "en": "A-Z", "de": "A-Z", "fr": "A-Z", "es": "A-Z", "it": "A-Z", "pt": "A-Z", "ru": "А-Я", "ar": "أ-ي"],
        "sort_z_to_a": ["tr": "Z-A", "en": "Z-A", "de": "Z-A", "fr": "Z-A", "es": "Z-A", "it": "Z-A", "pt": "Z-A", "ru": "Я-А", "ar": "ي-أ"],
        "hide_channel_names": ["tr": "Kanal İsimlerini Gizle", "en": "Hide Channels Name", "de": "Kanalnamen ausblenden", "fr": "Masquer les noms des chaînes", "es": "Ocultar nombres de canales", "it": "Nascondi nomi canali", "pt": "Ocultar nomes dos canais", "ru": "Скрыть названия каналов", "ar": "إخفاء أسماء القنوات"],
        "show_channel_names": ["tr": "Kanal İsimlerini Göster", "en": "Show Channels Name", "de": "Kanalnamen anzeigen", "fr": "Afficher les noms des chaînes", "es": "Mostrar nombres de canales", "it": "Mostra nomi canali", "pt": "Mostrar nomes dos canais", "ru": "Показать названия каналов", "ar": "إظهار أسماء القنوات"],
        "grid_view": ["tr": "Kart Görünümü", "en": "Grid View", "de": "Rasteransicht", "fr": "Vue en grille", "es": "Vista de cuadrícula", "it": "Vista griglia", "pt": "Visualização em grade", "ru": "Вид сеткой", "ar": "عرض شبكي"],
        "list_view": ["tr": "Liste Görünümü", "en": "List View", "de": "Listenansicht", "fr": "Vue en liste", "es": "Vista de lista", "it": "Vista elenco", "pt": "Visualização em lista", "ru": "Вид списком", "ar": "عرض قائمة"],
        "sorting": ["tr": "Sıralama", "en": "Sorting", "de": "Sortierung", "fr": "Tri", "es": "Clasificación", "it": "Ordinamento", "pt": "Ordenação", "ru": "Сортировка", "ar": "الفرز"],
        "update_playlist_content": ["tr": "Playlist İçeriğini Güncelle", "en": "Update Your Playlist Content", "de": "Playlist-Inhalt aktualisieren", "fr": "Mettre à jour le contenu de la playlist", "es": "Actualizar contenido de la lista", "it": "Aggiorna contenuto playlist", "pt": "Atualizar conteúdo da playlist", "ru": "Обновить содержимое плейлиста", "ar": "تحديث محتوى قائمة التشغيل"],
        "go_home": ["tr": "Ana Sayfaya Git", "en": "Go to Home", "de": "Zur Startseite", "fr": "Aller à l'accueil", "es": "Ir al inicio", "it": "Vai alla home", "pt": "Ir para início", "ru": "На главную", "ar": "الذهاب إلى الرئيسية"],
        "switch_playlist": ["tr": "Playlist Değiştir", "en": "Switch Playlist", "de": "Playlist wechseln", "fr": "Changer de playlist", "es": "Cambiar lista", "it": "Cambia playlist", "pt": "Trocar playlist", "ru": "Сменить плейлист", "ar": "تبديل قائمة التشغيل"],
        "cancel": ["tr": "İptal", "en": "Cancel", "de": "Abbrechen", "fr": "Annuler", "es": "Cancelar", "it": "Annulla", "pt": "Cancelar", "ru": "Отмена", "ar": "إلغاء"],
        "playlist_updated": ["tr": "Playlist güncellendi", "en": "Playlist updated", "de": "Playlist aktualisiert", "fr": "Playlist mise à jour", "es": "Lista actualizada", "it": "Playlist aggiornata", "pt": "Playlist atualizada", "ru": "Плейлист обновлен", "ar": "تم تحديث قائمة التشغيل"],
        "channel_names_hidden": ["tr": "Kanal isimleri gizlendi", "en": "Channel names hidden", "de": "Kanalnamen ausgeblendet", "fr": "Noms des chaînes masqués", "es": "Nombres de canales ocultos", "it": "Nomi canali nascosti", "pt": "Nomes dos canais ocultos", "ru": "Названия каналов скрыты", "ar": "تم إخفاء أسماء القنوات"],
        "channel_names_visible": ["tr": "Kanal isimleri gösteriliyor", "en": "Channel names visible", "de": "Kanalnamen sichtbar", "fr": "Noms des chaînes visibles", "es": "Nombres de canales visibles", "it": "Nomi canali visibili", "pt": "Nomes dos canais visíveis", "ru": "Названия каналов видимы", "ar": "أسماء القنوات ظاهرة"],
        "grid_view_enabled": ["tr": "Kart görünümü seçildi", "en": "Grid view selected", "de": "Rasteransicht ausgewählt", "fr": "Vue en grille sélectionnée", "es": "Vista de cuadrícula seleccionada", "it": "Vista griglia selezionata", "pt": "Visualização em grade selecionada", "ru": "Выбран вид сеткой", "ar": "تم اختيار العرض الشبكي"],
        "list_view_enabled": ["tr": "Liste görünümü seçildi", "en": "List view selected", "de": "Listenansicht ausgewählt", "fr": "Vue en liste sélectionnée", "es": "Vista de lista seleccionada", "it": "Vista elenco selezionata", "pt": "Visualização em lista selecionada", "ru": "Выбран вид списком", "ar": "تم اختيار عرض القائمة"],
        "channel_list": ["tr": "Kanal Listesi", "en": "Channel List", "de": "Kanalliste", "fr": "Liste des chaînes", "es": "Lista de canales", "it": "Elenco canali", "pt": "Lista de canais", "ru": "Список каналов", "ar": "قائمة القنوات"],
        "channels_list": ["tr": "Kanal Listesi", "en": "Channels List", "de": "Kanalliste", "fr": "Liste des chaînes", "es": "Lista de canales", "it": "Elenco canali", "pt": "Lista de canais", "ru": "Список каналов", "ar": "قائمة القنوات"],
        "audio_subtitle": ["tr": "Ses ve Altyazı", "en": "Audio & Subtitles", "de": "Audio & Untertitel", "fr": "Audio et sous-titres", "es": "Audio y subtítulos", "it": "Audio e sottotitoli", "pt": "Áudio e legendas", "ru": "Аудио и субтитры", "ar": "الصوت والترجمة"],
        "aspect_ratio": ["tr": "Görünüm Oranı", "en": "Aspect Ratio", "de": "Seitenverhältnis", "fr": "Format d'image", "es": "Relación de aspecto", "it": "Proporzioni", "pt": "Proporção", "ru": "Соотношение сторон", "ar": "نسبة العرض"],
        "speed": ["tr": "Hız", "en": "Speed", "de": "Geschwindigkeit", "fr": "Vitesse", "es": "Velocidad", "it": "Velocità", "pt": "Velocidade", "ru": "Скорость", "ar": "السرعة"],
        "multi_screen": ["tr": "Çoklu Ekran", "en": "Multi-Screen", "de": "Mehrfachbildschirm", "fr": "Multi-écran", "es": "Multicámara", "it": "Multi-schermo", "pt": "Multitela", "ru": "Мультиэкран", "ar": "شاشة متعددة"],
        "screen_locked": ["tr": "Ekran Kilitli", "en": "Screen Locked", "de": "Bildschirm gesperrt", "fr": "Écran verrouillé", "es": "Pantalla bloqueada", "it": "Schermo bloccato", "pt": "Tela bloqueada", "ru": "Экран заблокирован", "ar": "الشاشة مقفلة"],
        "epg_schedule": ["tr": "Program Akışı", "en": "EPG Schedule", "de": "EPG-Plan", "fr": "Guide EPG", "es": "Guía EPG", "it": "Guida EPG", "pt": "Grade EPG", "ru": "Расписание EPG", "ar": "جدول البرامج"],
        "movie_info": ["tr": "Film Bilgisi", "en": "Movie Info", "de": "Filminfo", "fr": "Infos du film", "es": "Información de la película", "it": "Info film", "pt": "Informações do filme", "ru": "Информация о фильме", "ar": "معلومات الفيلم"],
        "no_program_info": ["tr": "Program bilgisi bulunamadı", "en": "Program information not available", "de": "Keine Programminformation verfügbar", "fr": "Informations programme indisponibles", "es": "Información del programa no disponible", "it": "Informazioni programma non disponibili", "pt": "Informação de programa indisponível", "ru": "Информация о программе недоступна", "ar": "معلومات البرنامج غير متاحة"],
        "resume_from_last_position": ["tr": "Kaldığınız yerden devam ediliyor...", "en": "Resuming from where you left off...", "de": "Wiedergabe wird fortgesetzt...", "fr": "Reprise de la lecture...", "es": "Reanudando desde donde quedó...", "it": "Ripresa da dove eri rimasto...", "pt": "Retomando de onde você parou...", "ru": "Продолжение с последнего места...", "ar": "يتم الاستكمال من آخر موضع..."],
        "home": ["tr": "Ana Sayfa", "en": "Home", "de": "Startseite", "fr": "Accueil", "es": "Inicio", "it": "Home", "pt": "Início", "ru": "Главная", "ar": "الرئيسية"],
        "playlist_switch_unavailable": ["tr": "Playlist değiştirme için önce çıkış yapın", "en": "Use logout to switch playlist", "de": "Zum Wechseln der Playlist bitte abmelden", "fr": "Utilisez la déconnexion pour changer de playlist", "es": "Use cerrar sesión para cambiar de lista", "it": "Usa logout per cambiare playlist", "pt": "Use sair para trocar a playlist", "ru": "Для смены плейлиста выйдите из аккаунта", "ar": "استخدم تسجيل الخروج لتبديل قائمة التشغيل"],
        "newly_added": ["tr": "Yeni Eklenenler", "en": "Newly Added", "de": "Neu hinzugefügt", "fr": "Récemment ajoutés", "es": "Recién agregados", "it": "Appena aggiunti", "pt": "Recém adicionados", "ru": "Недавно добавленные", "ar": "المضاف حديثاً"],
        "aspect_fit": ["tr": "Sığdır", "en": "Fit", "de": "Anpassen", "fr": "Ajuster", "es": "Ajustar", "it": "Adatta", "pt": "Ajustar", "ru": "Вписать", "ar": "احتواء"],
        "aspect_fill": ["tr": "Doldur", "en": "Fill", "de": "Füllen", "fr": "Remplir", "es": "Rellenar", "it": "Riempi", "pt": "Preencher", "ru": "Заполнить", "ar": "ملء"],
        "aspect_stretch": ["tr": "Esnet", "en": "Stretch", "de": "Strecken", "fr": "Étirer", "es": "Estirar", "it": "Allunga", "pt": "Esticar", "ru": "Растянуть", "ar": "تمديد"],
        "content": ["tr": "İçerik", "en": "Content", "de": "Inhalt", "fr": "Contenu", "es": "Contenido", "it": "Contenuto", "pt": "Conteúdo", "ru": "Контент", "ar": "المحتوى"],
        "movie_loading": ["tr": "Film bilgileri yükleniyor...", "en": "Loading movie details...", "de": "Filmdetails werden geladen...", "fr": "Chargement des détails du film...", "es": "Cargando detalles de la película...", "it": "Caricamento dettagli film...", "pt": "Carregando detalhes do filme...", "ru": "Загрузка информации о фильме...", "ar": "جار تحميل تفاصيل الفيلم..."],
        "series_loading": ["tr": "Dizi bilgileri yükleniyor...", "en": "Loading series details...", "de": "Seriendetails werden geladen...", "fr": "Chargement des détails de la série...", "es": "Cargando detalles de la serie...", "it": "Caricamento dettagli serie...", "pt": "Carregando detalhes da série...", "ru": "Загрузка информации о сериале...", "ar": "جار تحميل تفاصيل المسلسل..."],
        "director": ["tr": "Yönetmen", "en": "Director", "de": "Regisseur", "fr": "Réalisateur", "es": "Director", "it": "Regista", "pt": "Diretor", "ru": "Режиссёр", "ar": "المخرج"],
        "cast": ["tr": "Oyuncular", "en": "Cast", "de": "Besetzung", "fr": "Distribution", "es": "Reparto", "it": "Cast", "pt": "Elenco", "ru": "Актёры", "ar": "طاقم التمثيل"],
        "genre": ["tr": "Tür", "en": "Genre", "de": "Genre", "fr": "Genre", "es": "Género", "it": "Genere", "pt": "Gênero", "ru": "Жанр", "ar": "النوع"],
        "rating": ["tr": "Puan", "en": "Rating", "de": "Bewertung", "fr": "Note", "es": "Calificación", "it": "Valutazione", "pt": "Avaliação", "ru": "Рейтинг", "ar": "التقييم"],
        "summary": ["tr": "Özet", "en": "Summary", "de": "Zusammenfassung", "fr": "Résumé", "es": "Resumen", "it": "Riepilogo", "pt": "Resumo", "ru": "Описание", "ar": "الملخص"],
        "show_summary": ["tr": "Özeti Göster", "en": "Show Summary", "de": "Zusammenfassung anzeigen", "fr": "Afficher le résumé", "es": "Mostrar resumen", "it": "Mostra riepilogo", "pt": "Mostrar resumo", "ru": "Показать описание", "ar": "عرض الملخص"],
        "summary_not_available": ["tr": "Özet bulunamadı.", "en": "Summary not available.", "de": "Zusammenfassung nicht verfügbar.", "fr": "Résumé non disponible.", "es": "Resumen no disponible.", "it": "Riepilogo non disponibile.", "pt": "Resumo não disponível.", "ru": "Описание недоступно.", "ar": "الملخص غير متاح."],
        "ok": ["tr": "Tamam", "en": "OK", "de": "OK", "fr": "OK", "es": "OK", "it": "OK", "pt": "OK", "ru": "ОК", "ar": "موافق"],
        "retry": ["tr": "Tekrar Dene", "en": "Retry", "de": "Erneut versuchen", "fr": "Réessayer", "es": "Reintentar", "it": "Riprova", "pt": "Tentar novamente", "ru": "Повторить", "ar": "إعادة المحاولة"],
        "go_back": ["tr": "Geri Dön", "en": "Go Back", "de": "Zurück", "fr": "Retour", "es": "Volver", "it": "Torna indietro", "pt": "Voltar", "ru": "Вернуться", "ar": "رجوع"],
        "season": ["tr": "Sezon", "en": "Season", "de": "Staffel", "fr": "Saison", "es": "Temporada", "it": "Stagione", "pt": "Temporada", "ru": "Сезон", "ar": "الموسم"],
        "episode": ["tr": "Bölüm", "en": "Episode", "de": "Folge", "fr": "Épisode", "es": "Episodio", "it": "Episodio", "pt": "Episódio", "ru": "Серия", "ar": "الحلقة"],
        "watched": ["tr": "izlendi", "en": "watched", "de": "angesehen", "fr": "regardé", "es": "visto", "it": "guardato", "pt": "assistido", "ru": "просмотрено", "ar": "تمت المشاهدة"],
        "minutes_short": ["tr": "dk", "en": "min", "de": "Min", "fr": "min", "es": "min", "it": "min", "pt": "min", "ru": "мин", "ar": "د"],
        "url_build_failed": ["tr": "URL oluşturulamadı", "en": "Failed to build URL", "de": "URL konnte nicht erstellt werden", "fr": "Échec de création de l'URL", "es": "Error al crear la URL", "it": "Impossibile creare l'URL", "pt": "Falha ao criar URL", "ru": "Не удалось создать URL", "ar": "فشل في إنشاء الرابط"],
        "invalid_episode_id": ["tr": "Geçersiz bölüm ID", "en": "Invalid episode ID", "de": "Ungültige Folgen-ID", "fr": "ID d'épisode invalide", "es": "ID de episodio inválido", "it": "ID episodio non valido", "pt": "ID de episódio inválido", "ru": "Неверный ID серии", "ar": "معرف حلقة غير صالح"],
        "invalid_series_id": ["tr": "Geçersiz dizi ID", "en": "Invalid series ID", "de": "Ungültige Serien-ID", "fr": "ID de série invalide", "es": "ID de serie inválido", "it": "ID serie non valido", "pt": "ID de série inválido", "ru": "Неверный ID сериала", "ar": "معرف مسلسل غير صالح"],
        "no_episodes_in_season": ["tr": "Bu sezonda bölüm yok", "en": "No episodes in this season", "de": "Keine Folgen in dieser Staffel", "fr": "Aucun épisode dans cette saison", "es": "No hay episodios en esta temporada", "it": "Nessun episodio in questa stagione", "pt": "Sem episódios nesta temporada", "ru": "Нет серий в этом сезоне", "ar": "لا توجد حلقات في هذا الموسم"],
        "no_info": ["tr": "Bilgi yok", "en": "No info", "de": "Keine Info", "fr": "Pas d'info", "es": "Sin info", "it": "Nessuna info", "pt": "Sem info", "ru": "Нет информации", "ar": "لا توجد معلومات"],
        "now_badge": ["tr": "ŞİMDİ", "en": "NOW", "de": "JETZT", "fr": "MAINTENANT", "es": "AHORA", "it": "ORA", "pt": "AGORA", "ru": "СЕЙЧАС", "ar": "الآن"],
        "no_description_available": ["tr": "Açıklama bulunamadı", "en": "No description available", "de": "Keine Beschreibung verfügbar", "fr": "Aucune description disponible", "es": "Sin descripción disponible", "it": "Nessuna descrizione disponibile", "pt": "Sem descrição disponível", "ru": "Описание недоступно", "ar": "لا يوجد وصف"],
        "not_available": ["tr": "Yok", "en": "N/A", "de": "K.A.", "fr": "N/D", "es": "N/D", "it": "N/D", "pt": "N/D", "ru": "Н/Д", "ar": "غير متاح"],
        "track": ["tr": "Parça", "en": "Track", "de": "Spur", "fr": "Piste", "es": "Pista", "it": "Traccia", "pt": "Faixa", "ru": "Дорожка", "ar": "مسار"],
        "cast_devices": ["tr": "Cast Cihazları", "en": "Cast Devices", "de": "Cast-Geräte", "fr": "Appareils Cast", "es": "Dispositivos Cast", "it": "Dispositivi Cast", "pt": "Dispositivos Cast", "ru": "Устройства Cast", "ar": "أجهزة البث"],
        "airplay": ["tr": "AirPlay", "en": "AirPlay", "de": "AirPlay", "fr": "AirPlay", "es": "AirPlay", "it": "AirPlay", "pt": "AirPlay", "ru": "AirPlay", "ar": "AirPlay"],
        "airplay_panel_hint": ["tr": "AirPlay cihazı seçmek için aşağıdaki düğmeye dokunun", "en": "Tap the button below to choose an AirPlay device", "de": "Tippen Sie unten, um ein AirPlay-Gerät auszuwählen", "fr": "Touchez le bouton ci-dessous pour choisir un appareil AirPlay", "es": "Toque el botón de abajo para elegir un dispositivo AirPlay", "it": "Tocca il pulsante qui sotto per scegliere un dispositivo AirPlay", "pt": "Toque no botão abaixo para escolher um dispositivo AirPlay", "ru": "Нажмите кнопку ниже, чтобы выбрать устройство AirPlay", "ar": "اضغط الزر أدناه لاختيار جهاز AirPlay"],
        "airplay_select_device": ["tr": "AirPlay Cihazı Seç", "en": "Select AirPlay Device", "de": "AirPlay-Gerät wählen", "fr": "Choisir un appareil AirPlay", "es": "Seleccionar dispositivo AirPlay", "it": "Seleziona dispositivo AirPlay", "pt": "Selecionar dispositivo AirPlay", "ru": "Выбрать устройство AirPlay", "ar": "اختر جهاز AirPlay"],
        "airplay_change_device": ["tr": "AirPlay Cihazını Değiştir", "en": "Change AirPlay Device", "de": "AirPlay-Gerät ändern", "fr": "Changer d'appareil AirPlay", "es": "Cambiar dispositivo AirPlay", "it": "Cambia dispositivo AirPlay", "pt": "Alterar dispositivo AirPlay", "ru": "Сменить устройство AirPlay", "ar": "تغيير جهاز AirPlay"],
        "connected_device": ["tr": "Bağlı Cihaz", "en": "Connected Device", "de": "Verbundenes Gerät", "fr": "Appareil connecté", "es": "Dispositivo conectado", "it": "Dispositivo connesso", "pt": "Dispositivo conectado", "ru": "Подключенное устройство", "ar": "الجهاز المتصل"],
        "disconnect": ["tr": "Bağlantıyı Kes", "en": "Disconnect", "de": "Trennen", "fr": "Déconnecter", "es": "Desconectar", "it": "Disconnetti", "pt": "Desconectar", "ru": "Отключить", "ar": "قطع الاتصال"],
        "searching_devices": ["tr": "Cihazlar aranıyor...", "en": "Searching devices...", "de": "Geräte werden gesucht...", "fr": "Recherche d'appareils...", "es": "Buscando dispositivos...", "it": "Ricerca dispositivi...", "pt": "Procurando dispositivos...", "ru": "Поиск устройств...", "ar": "جار البحث عن الأجهزة..."],
        "no_cast_devices": ["tr": "Cast cihazı bulunamadı", "en": "No cast device found", "de": "Kein Cast-Gerät gefunden", "fr": "Aucun appareil Cast trouvé", "es": "No se encontró dispositivo Cast", "it": "Nessun dispositivo Cast trovato", "pt": "Nenhum dispositivo Cast encontrado", "ru": "Устройства Cast не найдены", "ar": "لم يتم العثور على جهاز بث"],
        "cast_connected": ["tr": "Cast bağlandı", "en": "Cast connected", "de": "Cast verbunden", "fr": "Cast connecté", "es": "Cast conectado", "it": "Cast connesso", "pt": "Cast conectado", "ru": "Cast подключен", "ar": "تم الاتصال بالبث"],
        "cast_disconnected": ["tr": "Cast bağlantısı kesildi", "en": "Cast disconnected", "de": "Cast getrennt", "fr": "Cast déconnecté", "es": "Cast desconectado", "it": "Cast disconnesso", "pt": "Cast desconectado", "ru": "Cast отключен", "ar": "تم قطع البث"],
        "add_new_playlist": ["tr": "Yeni Ekle / Düzenle", "en": "Add New / Edit", "de": "Neu hinzufügen / Bearbeiten", "fr": "Nouveau / Modifier", "es": "Agregar nuevo / Editar", "it": "Aggiungi nuovo / Modifica", "pt": "Adicionar novo / Editar", "ru": "Добавить новый / Изменить", "ar": "إضافة جديد / تعديل"],
        "resume_or_start_over": ["tr": "Devam Et veya Baştan Başla", "en": "Resume or Start Over", "de": "Fortsetzen oder neu starten", "fr": "Reprendre ou recommencer", "es": "Reanudar o empezar de nuevo", "it": "Riprendi o ricomincia", "pt": "Retomar ou recomeçar", "ru": "Продолжить или начать заново", "ar": "استئناف أو البدء من جديد"],
        "resume_desc": ["tr": "Kaldığınız yerden devam etmek ister misiniz?", "en": "Do you want to resume from where you left off?", "de": "Möchten Sie dort weitermachen, wo Sie aufgehört haben?", "fr": "Voulez-vous reprendre là où vous vous étiez arrêté ?", "es": "¿Quieres reanudar desde donde lo dejaste?", "it": "Vuoi riprendere da dove avevi interrotto?", "pt": "Deseja retomar de onde parou?", "ru": "Хотите продолжить с того места, где остановились?", "ar": "هل تريد الاستئناف من حيث توقفت؟"]
    ]
    
    func t(_ key: String) -> String {
        return translations[key]?[language] ?? translations[key]?["en"] ?? key
    }
}
