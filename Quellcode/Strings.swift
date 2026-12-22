import Foundation

// Übersetzungen. Schlüssel ist der deutsche Text; ein Zusatz nach „¦“ unterscheidet gleiche Wörter und wird nicht angezeigt.

enum Language: String, CaseIterable {
    case de, en, es, ru
    var title: String { ["Deutsch", "English", "Español", "Русский"][Language.allCases.firstIndex(of: self)!] }

    /// Sprache dieses Programmstarts: eigene Auswahl, sonst Systemsprache, sonst Englisch.
    static let current: Language = {
        let wanted = UserDefaults.standard.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages
        for w in wanted { if let l = Language(rawValue: String(w.prefix(2)).lowercased()) { return l } }
        return .en
    }()

    /// Eigene Auswahl oder nil für „wie das System“.
    static var chosen: Language? {
        get { UserDefaults.standard.string(forKey: "Sprache").flatMap(Language.init) }
        set {
            UserDefaults.standard.set(newValue?.rawValue, forKey: "Sprache")
            if let l = newValue { UserDefaults.standard.set([l.rawValue], forKey: "AppleLanguages") }
            else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        }
    }
}

func L(_ key: String, in lang: Language = .current) -> String {
    if lang != .de, let t = translations[key] { return t[lang == .en ? 0 : lang == .es ? 1 : 2] }
    return key.components(separatedBy: "¦")[0]
}
func L(_ key: String, _ args: CVarArg...) -> String { String(format: L(key), arguments: args) }

/// Name in den Anführungszeichen der Sprache
func quoted(_ s: String) -> String {
    switch Language.current { case .de: return "„\(s)“"; case .en: return "“\(s)”"; default: return "«\(s)»" }
}

/// Größenangabe in der Sprache der App
func bytes(_ n: Int64) -> String {
    let units = Language.current == .ru ? ["Б", "КБ", "МБ", "ГБ", "ТБ"] : ["B", "KB", "MB", "GB", "TB"]
    var v = Double(n), i = 0
    while v >= 999.5, i < units.count - 1 { v /= 1000; i += 1 }
    let s = String(format: i < 2 || v >= 100 ? "%.0f" : "%.1f", v)
    return (Language.current == .en ? s : s.replacingOccurrences(of: ".", with: ",")) + " " + units[i]
}

let translations: [String: [String]] = [
    // Fehler und Hinweise des Kerns
    "Das Passwort fehlt oder ist falsch.": ["The password is missing or wrong.", "Falta la contraseña o es incorrecta.", "Пароль не указан или неверен."],
    "Der Vorgang wurde abgebrochen.": ["The operation was cancelled.", "La operación se ha cancelado.", "Операция отменена."],
    "TAR (ohne Kompression)": ["TAR (no compression)", "TAR (sin compresión)", "TAR (без сжатия)"],
    "Unbekannter Fehler": ["Unknown error", "Error desconocido", "Неизвестная ошибка"],
    "Dieses Archiv ist auf eine Weise verschlüsselt, die nicht unterstützt wird. Passwörter funktionieren nur bei ZIP-Archiven.": ["This archive uses a type of encryption that is not supported. Passwords only work with ZIP archives.", "Este archivo usa un tipo de cifrado no compatible. Las contraseñas solo funcionan con archivos ZIP.", "Этот архив зашифрован неподдерживаемым способом. Пароли работают только с архивами ZIP."],
    "Die Datei ist kein lesbares Archiv oder sie ist beschädigt.": ["The file is not a readable archive, or it is damaged.", "El fichero no es un archivo comprimido legible o está dañado.", "Файл не является читаемым архивом или повреждён."],
    "Prüfsummenfehler, die Daten sind beschädigt (%@).": ["Checksum error, the data is damaged (%@).", "Error de suma de comprobación: los datos están dañados (%@).", "Ошибка контрольной суммы, данные повреждены (%@)."],
    "Prüfsummenfehler, die Daten sind beschädigt.": ["Checksum error, the data is damaged.", "Error de suma de comprobación: los datos están dañados.", "Ошибка контрольной суммы, данные повреждены."],
    "Das Archiv ist unvollständig (%@).": ["The archive is incomplete (%@).", "El archivo está incompleto (%@).", "Архив неполный (%@)."],
    "Archiv": ["Archive", "Archivo", "Архив"],
    "Einzelne gepackte Datei": ["Single compressed file", "Fichero comprimido único", "Отдельный сжатый файл"],
    "Unbekannt": ["Unknown", "Desconocido", "Неизвестно"],
    "Der Zielordner ist nicht erreichbar.": ["The destination folder cannot be reached.", "No se puede acceder a la carpeta de destino.", "Папка назначения недоступна."],
    "unsicherer Pfad, übersprungen": ["unsafe path, skipped", "ruta no segura, omitida", "небезопасный путь, пропущено"],
    "Ordner nicht anlegbar": ["cannot create folder", "no se puede crear la carpeta", "не удалось создать папку"],
    "Sonderdatei, übersprungen": ["special file, skipped", "fichero especial, omitido", "специальный файл, пропущен"],
    "unsicherer Verweis": ["unsafe link", "enlace no seguro", "небезопасная ссылка"],
    "Das Ziel des Verweises fehlt": ["The link target is missing", "Falta el destino del enlace", "Объект ссылки отсутствует"],
    "nicht lesbar": ["not readable", "no se puede leer", "не читается"],
    "Ordner nicht lesbar": ["folder not readable", "no se puede leer la carpeta", "папка не читается"],
    "%@ wurde während des Packens verändert.": ["%@ was changed while being packed.", "%@ se modificó durante la compresión.", "Файл %@ изменился во время упаковки."],
    "Es gibt nichts zu packen.": ["There is nothing to pack.", "No hay nada que comprimir.", "Нечего упаковывать."],
    "Dieses Archiv kann nur gelesen werden.": ["This archive is read-only.", "Este archivo es de solo lectura.", "Этот архив доступен только для чтения."],
    "Das Archiv enthält unsichere Pfade und wird nicht verändert.": ["The archive contains unsafe paths and will not be changed.", "El archivo contiene rutas no seguras y no se modificará.", "Архив содержит небезопасные пути и не будет изменён."],
    "Danach wäre das Archiv leer. Lösche stattdessen die ganze Archivdatei.": ["This would leave the archive empty. Delete the whole archive file instead.", "El archivo quedaría vacío. Elimina el archivo completo en su lugar.", "Архив станет пустым. Удалите вместо этого весь файл архива."],
    // Dialoge
    "Abbrechen": ["Cancel", "Cancelar", "Отмена"],
    "Auswählen …": ["Choose…", "Elegir…", "Выбрать…"],
    "Auswählen": ["Choose", "Elegir", "Выбрать"],
    "Speichern (ohne Kompression)": ["Store (no compression)", "Almacenar (sin compresión)", "Без сжатия"],
    "Schnell": ["Fast", "Rápida", "Быстрое"],
    "Normal": ["Normal", "Normal", "Обычное"],
    "Beste (langsam)": ["Best (slow)", "Máxima (lenta)", "Максимальное (медленно)"],
    "Originale danach in den Papierkorb legen": ["Move originals to the Trash afterwards", "Mover después los originales a la Papelera", "Затем переместить оригиналы в Корзину"],
    "%d Objekte": ["%d items", "%d elementos", "Объекты (%d)"],
    "%@ zu einem Archiv packen": ["Pack %@ into an archive", "Comprimir %@ en un archivo", "Упаковать в архив: %@"],
    "Packen": ["Pack", "Comprimir", "Упаковать"],
    "Archivname:": ["Archive name:", "Nombre del archivo:", "Имя архива:"],
    "Speichern in:": ["Save in:", "Guardar en:", "Сохранить в:"],
    "Format:": ["Format:", "Formato:", "Формат:"],
    "Kompression:": ["Compression:", "Compresión:", "Сжатие:"],
    "Passwort:": ["Password:", "Contraseña:", "Пароль:"],
    "Wiederholen:": ["Repeat:", "Repetir:", "Повторите:"],
    "Passwörter gibt es nur für ZIP (AES-256). Dateinamen bleiben auch mit Passwort sichtbar.": ["Passwords are only available for ZIP (AES-256). File names stay visible even with a password.", "Las contraseñas solo están disponibles para ZIP (AES-256). Los nombres de los ficheros siguen siendo visibles.", "Пароли доступны только для ZIP (AES-256). Имена файлов остаются видимыми даже с паролем."],
    "Bitte gib einen gültigen Archivnamen ein.": ["Please enter a valid archive name.", "Introduce un nombre de archivo válido.", "Введите допустимое имя архива."],
    "Den Zielordner gibt es nicht.": ["The destination folder does not exist.", "La carpeta de destino no existe.", "Папка назначения не существует."],
    "Die beiden Passwörter stimmen nicht überein.": ["The two passwords do not match.", "Las dos contraseñas no coinciden.", "Пароли не совпадают."],
    "Nachfragen": ["Ask", "Preguntar", "Спрашивать"],
    "Überschreiben": ["Overwrite", "Sobrescribir", "Заменить"],
    "Überspringen": ["Skip", "Omitir", "Пропустить"],
    "Automatisch umbenennen": ["Rename automatically", "Renombrar automáticamente", "Переименовать автоматически"],
    "Zielordner danach im Finder zeigen": ["Show destination in Finder afterwards", "Mostrar después el destino en el Finder", "Затем показать папку в Finder"],
    "Entpacken": ["Extract", "Extraer", "Извлечь"],
    "Entpacken nach:": ["Extract to:", "Extraer en:", "Извлечь в:"],
    "Vorhandene Dateien:": ["Existing files:", "Ficheros existentes:", "Если файл есть:"],
    "Bitte wähle einen Zielordner.": ["Please choose a destination folder.", "Elige una carpeta de destino.", "Выберите папку назначения."],
    "Zeit %@": ["Time %@", "Tiempo %@", "Прошло %@"],
    "Rest etwa %@": ["about %@ left", "quedan unos %@", "осталось около %@"],
    // Hauptfenster
    "Eine Ebene höher": ["Up one level", "Subir un nivel", "На уровень выше"],
    "Eine Ebene höher (Rücktaste)": ["Up one level (Backspace)", "Subir un nivel (Retroceso)", "На уровень выше (Backspace)"],
    "Adresse": ["Address", "Dirección", "Адрес"],
    "Suchen": ["Find", "Buscar", "Поиск"],
    "Name": ["Name", "Nombre", "Имя"], "Größe": ["Size", "Tamaño", "Размер"],
    "Typ": ["Type", "Tipo", "Тип"], "Geändert": ["Modified", "Modificado", "Изменён"],
    "Öffnen": ["Open", "Abrir", "Открыть"], "Hinzufügen …": ["Add…", "Añadir…", "Добавить…"],
    "Entpacken nach …": ["Extract to…", "Extraer en…", "Извлечь в…"], "Hier entpacken": ["Extract here", "Extraer aquí", "Извлечь здесь"],
    "Testen": ["Test", "Probar", "Проверить"], "Info": ["Info", "Información", "Сведения"], "Löschen": ["Delete", "Eliminar", "Удалить"],
    "Hinzufügen": ["Add", "Añadir", "Добавить"], "Entpacken nach": ["Extract to", "Extraer en", "Извлечь в"], "Ansehen": ["View", "Ver", "Просмотр"],
    "Dateien zu einem Archiv packen": ["Pack files into an archive", "Comprimir ficheros en un archivo", "Упаковать файлы в архив"],
    "Archiv in einen Ordner entpacken": ["Extract archive to a folder", "Extraer el archivo en una carpeta", "Извлечь архив в папку"],
    "Archiv auf Fehler prüfen": ["Check archive for errors", "Comprobar si el archivo tiene errores", "Проверить архив на ошибки"],
    "Auswahl öffnen": ["Open selection", "Abrir la selección", "Открыть выбранное"], "Auswahl löschen": ["Delete selection", "Eliminar la selección", "Удалить выбранное"],
    "Dateien suchen": ["Find files", "Buscar ficheros", "Найти файлы"], "Informationen anzeigen": ["Show information", "Mostrar información", "Показать сведения"],
    "Ordner": ["Folder", "Carpeta", "Папка"], "Datei": ["File", "Fichero", "Файл"], "%@-Datei": ["%@ file", "Fichero %@", "Файл %@"], "Verweis": ["Link", "Enlace", "Ссылка"],
    "Der Ordner lässt sich nicht öffnen.": ["The folder cannot be opened.", "No se puede abrir la carpeta.", "Не удаётся открыть папку."],
    "Ordner: %d, Dateien: %d, %@": ["Folders: %d, files: %d, %@", "Carpetas: %d, ficheros: %d, %@", "Папок: %d, файлов: %d, %@"],
    "Nichts ausgewählt": ["Nothing selected", "Nada seleccionado", "Ничего не выбрано"],
    "Ausgewählt: %@": ["Selected: %@", "Seleccionado: %@", "Выбрано: %@"], "Gesamt: %@": ["Total: %@", "Total: %@", "Всего: %@"],
    "verschlüsselt": ["encrypted", "cifrado", "зашифрован"], "nur lesbar": ["read-only", "solo lectura", "только чтение"],
    "dd.MM.yyyy HH:mm": ["yyyy-MM-dd HH:mm", "dd/MM/yyyy HH:mm", "dd.MM.yyyy HH:mm"],
    "Mit Passwort geschützt": ["Password protected", "Protegido con contraseña", "Защищено паролем"],
    "Archiv wird gelesen": ["Reading archive", "Leyendo el archivo", "Чтение архива"],
    "Vorsicht bei diesem Archiv": ["Be careful with this archive", "Cuidado con este archivo", "Осторожно с этим архивом"],
    "Einträge mit unsicheren Pfaden: %d. Sie werden weder angezeigt noch entpackt.": ["Entries with unsafe paths: %d. They are neither shown nor extracted.", "Entradas con rutas no seguras: %d. No se muestran ni se extraen.", "Записей с небезопасными путями: %d. Они не показываются и не извлекаются."],
    "Diesen Ort gibt es nicht.": ["This location does not exist.", "Esta ubicación no existe.", "Такого места не существует."],
    "Datei wird entpackt": ["Extracting file", "Extrayendo el fichero", "Извлечение файла"],
    "Das hat nicht geklappt.": ["That did not work.", "No ha funcionado.", "Не получилось."],
    "Verschlüsselte %@-Archive werden nicht unterstützt. Passwörter funktionieren nur bei ZIP.": ["Encrypted %@ archives are not supported. Passwords only work with ZIP.", "Los archivos %@ cifrados no son compatibles. Las contraseñas solo funcionan con ZIP.", "Зашифрованные архивы %@ не поддерживаются. Пароли работают только с ZIP."],
    "Das Passwort ist falsch": ["The password is wrong", "La contraseña es incorrecta", "Неверный пароль"],
    "Passwort eingeben": ["Enter password", "Introduce la contraseña", "Введите пароль"],
    "%@ ist geschützt.": ["%@ is protected.", "%@ está protegido.", "Архив %@ защищён."],
    "%@ gibt es schon.": ["%@ already exists.", "%@ ya existe.", "%@ уже существует."],
    "Ort: %@": ["Location: %@", "Ubicación: %@", "Расположение: %@"], "Umbenennen": ["Rename", "Renombrar", "Переименовать"],
    "Für alle weiteren Dateien übernehmen": ["Apply to all remaining files", "Aplicar a todos los ficheros restantes", "Применить ко всем остальным файлам"],
    "… und %d weitere": ["… and %d more", "… y %d más", "… и ещё %d"],
    "Welche Dateien oder Ordner sollen ins Archiv?": ["Which files or folders should go into the archive?", "¿Qué ficheros o carpetas quieres incluir en el archivo?", "Какие файлы или папки добавить в архив?"],
    "Das Archiv kann nicht sich selbst enthalten.": ["The archive cannot contain itself.", "El archivo no puede contenerse a sí mismo.", "Архив не может содержать сам себя."],
    "Bitte wähle einen anderen Namen.": ["Please choose a different name.", "Elige otro nombre.", "Выберите другое имя."],
    "Beim Ersetzen geht der bisherige Inhalt verloren.": ["Replacing it discards its current contents.", "Al reemplazarlo se perderá su contenido actual.", "При замене текущее содержимое будет потеряно."],
    "Ersetzen": ["Replace", "Reemplazar", "Заменить"],
    "Archiv wird erstellt": ["Creating archive", "Creando el archivo", "Создание архива"],
    "Die Originale konnten nicht in den Papierkorb gelegt werden.": ["The originals could not be moved to the Trash.", "No se pudieron mover los originales a la Papelera.", "Не удалось переместить оригиналы в Корзину."],
    "Nicht alles wurde gepackt. Die Originale bleiben deshalb erhalten.": ["Not everything was packed, so the originals were kept.", "No se comprimió todo, por lo que se conservan los originales.", "Упаковано не всё, поэтому оригиналы сохранены."],
    "Nicht alles wurde gepackt.": ["Not everything was packed.", "No se comprimió todo.", "Упаковано не всё."],
    "Hinzufügen geht bei ZIP, 7z und TAR ohne Passwort.": ["Files can be added to ZIP, 7z and TAR archives without a password.", "Se pueden añadir ficheros a archivos ZIP, 7z y TAR sin contraseña.", "Добавлять файлы можно в архивы ZIP, 7z и TAR без пароля."],
    "%@ hinzufügen?": ["Add %@?", "¿Añadir %@?", "Добавить: %@?"],
    "Gleichnamige Dateien im Archiv werden ersetzt.": ["Files with the same name in the archive will be replaced.", "Se reemplazarán los ficheros del archivo con el mismo nombre.", "Одноимённые файлы в архиве будут заменены."],
    "Dateien werden hinzugefügt": ["Adding files", "Añadiendo ficheros", "Добавление файлов"],
    "Nicht alles wurde hinzugefügt.": ["Not everything was added.", "No se añadió todo.", "Добавлено не всё."],
    "%@ aus dem Archiv löschen?": ["Delete %@ from the archive?", "¿Eliminar %@ del archivo?", "Удалить из архива: %@?"],
    "Das lässt sich nicht rückgängig machen.": ["This cannot be undone.", "Esta acción no se puede deshacer.", "Это действие нельзя отменить."],
    "Dateien werden gelöscht": ["Deleting files", "Eliminando ficheros", "Удаление файлов"],
    "%@ in den Papierkorb legen?": ["Move %@ to the Trash?", "¿Mover %@ a la Papelera?", "Переместить в Корзину: %@?"],
    "In den Papierkorb": ["Move to Trash", "Mover a la Papelera", "В Корзину"],
    "Löschen nicht möglich.": ["Cannot delete.", "No se puede eliminar.", "Не удаётся удалить."],
    "%@ entpacken": ["Extract %@", "Extraer %@", "Извлечь: %@"],
    "In neuen Ordner %@ entpacken": ["Extract into new folder %@", "Extraer en una carpeta nueva %@", "Извлечь в новую папку %@"],
    "Jedes Archiv in einen eigenen Ordner entpacken": ["Extract each archive into its own folder", "Extraer cada archivo en su propia carpeta", "Извлечь каждый архив в отдельную папку"],
    "Archiv wird entpackt": ["Extracting archive", "Extrayendo el archivo", "Извлечение архива"],
    "Entpackte Dateien: %d": ["Files extracted: %d", "Ficheros extraídos: %d", "Извлечено файлов: %d"],
    "übersprungen: %d": ["skipped: %d", "omitidos: %d", "пропущено: %d"],
    "Beim Entpacken gab es Probleme.": ["There were problems while extracting.", "Hubo problemas durante la extracción.", "При извлечении возникли проблемы."],
    "Archiv wird getestet": ["Testing archive", "Probando el archivo", "Проверка архива"],
    "Keine Fehler gefunden": ["No errors found", "No se encontraron errores", "Ошибок не найдено"],
    "Geprüfte Dateien: %d": ["Files checked: %d", "Ficheros comprobados: %d", "Проверено файлов: %d"],
    "Das Archiv ist beschädigt.": ["The archive is damaged.", "El archivo está dañado.", "Архив повреждён."],
    "Format: %@": ["Format: %@", "Formato: %@", "Формат: %@"], "Dateien: %d": ["Files: %d", "Ficheros: %d", "Файлов: %d"], "Ordner: %d": ["Folders: %d", "Carpetas: %d", "Папок: %d"],
    "Entpackt: %@": ["Unpacked: %@", "Sin comprimir: %@", "Исходный размер: %@"], "Gepackt: %@": ["Packed: %@", "Comprimido: %@", "В архиве: %@"],
    "Passwort: %@": ["Password: %@", "Contraseña: %@", "Пароль: %@"], "Änderbar: %@": ["Editable: %@", "Modificable: %@", "Можно изменять: %@"],
    "ja": ["yes", "sí", "да"], "nein": ["no", "no", "нет"],
    "Typ: %@": ["Type: %@", "Tipo: %@", "Тип: %@"], "Größe: %@": ["Size: %@", "Tamaño: %@", "Размер: %@"], "Geändert: %@": ["Modified: %@", "Modificado: %@", "Изменён: %@"],
    "Das Herausziehen hat nicht geklappt.": ["Dragging the file out did not work.", "No se pudo arrastrar el fichero fuera.", "Не удалось перетащить файл из архива."],
    // Menüs
    "Über OS RAR": ["About OS RAR", "Acerca de OS RAR", "Об OS RAR"], "OS RAR ausblenden": ["Hide OS RAR", "Ocultar OS RAR", "Скрыть OS RAR"], "OS RAR beenden": ["Quit OS RAR", "Salir de OS RAR", "Завершить OS RAR"],
    "Datei¦Menü": ["File", "Archivo", "Файл"], "Öffnen …": ["Open…", "Abrir…", "Открыть…"], "Fenster schließen": ["Close Window", "Cerrar ventana", "Закрыть окно"],
    "Bearbeiten": ["Edit", "Edición", "Правка"], "Widerrufen": ["Undo", "Deshacer", "Отменить"], "Ausschneiden": ["Cut", "Cortar", "Вырезать"], "Kopieren": ["Copy", "Copiar", "Скопировать"],
    "Einsetzen": ["Paste", "Pegar", "Вставить"], "Alles auswählen": ["Select All", "Seleccionar todo", "Выбрать все"],
    "Befehle": ["Commands", "Acciones", "Команды"], "Fenster": ["Window", "Ventana", "Окно"], "Im Dock ablegen": ["Minimize", "Minimizar", "Свернуть"], "Zoomen": ["Zoom", "Zoom", "Изменить масштаб"],
    "Sprache": ["Language", "Idioma", "Язык"], "Wie das System": ["Same as system", "Igual que el sistema", "Как в системе"],
    "OS RAR neu starten?": ["Restart OS RAR?", "¿Reiniciar OS RAR?", "Перезапустить OS RAR?"],
    "Die neue Sprache gilt nach dem Neustart der App.": ["The new language takes effect after the app restarts.", "El nuevo idioma se aplicará al reiniciar la app.", "Новый язык вступит в силу после перезапуска приложения."],
    "Neu starten": ["Restart", "Reiniciar", "Перезапустить"], "Später": ["Later", "Más tarde", "Позже"],
]
