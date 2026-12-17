import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import '../config/api_config.dart';

const Color accentColor = Color(0xFF3ECF8E);

class UsersAdminPage extends StatefulWidget {
  final String jwt;

  const UsersAdminPage({
    super.key,
    required this.jwt,
  });

  @override
  State<UsersAdminPage> createState() => _UsersAdminPageState();
}

class _UsersAdminPageState extends State<UsersAdminPage> {
  final FlutterSecureStorage secureStorage =
  const FlutterSecureStorage();

  bool loading = true;
  bool exportandoEmpresas = false;

  String? errorMessage;

  List<UserItem> users = [];
  List<CourseItem> courses = [];

  Map<String, String> get requestHeaders => {
    'Content-Type': 'application/json; charset=UTF-8',
    'Authorization': 'Bearer ${widget.jwt}',
  };

  @override
  void initState() {
    super.initState();
    cargarDatos();
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  bool _isSuccess(http.Response response) {
    return response.statusCode >= 200 &&
        response.statusCode < 300;
  }

  String _responseMessage(http.Response response) {
    final text = utf8.decode(
      response.bodyBytes,
      allowMalformed: true,
    ).trim();

    try {
      final decoded = jsonDecode(text);

      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'] ?? decoded['error'];

        if (message != null) {
          final value = message.toString().trim();

          if (value.isNotEmpty) {
            return value.length > 300
                ? '${value.substring(0, 300)}…'
                : value;
          }
        }
      }
    } catch (_) {
      // La respuesta puede ser texto en lugar de JSON.
    }

    if (text.isEmpty || text.startsWith('<')) {
      return 'Error HTTP ${response.statusCode}';
    }

    return text.length > 300
        ? '${text.substring(0, 300)}…'
        : text;
  }

  Future<void> cargarDatos() async {
    if (!mounted) return;

    setState(() {
      loading = true;
      errorMessage = null;
    });

    try {
      final responses = await Future.wait([
        http.get(
          Uri.parse(ApiConfig.adminUsers),
          headers: requestHeaders,
        ),
        http.get(
          Uri.parse(ApiConfig.courses),
          headers: requestHeaders,
        ),
      ]).timeout(const Duration(seconds: 90));

      final usersResponse = responses[0];
      final coursesResponse = responses[1];

      if (usersResponse.statusCode == 401 ||
          coursesResponse.statusCode == 401) {
        await secureStorage.delete(key: 'jwt');

        throw Exception(
          'Sesión caducada. Vuelve a iniciar sesión.',
        );
      }

      if (!_isSuccess(usersResponse)) {
        throw Exception(
          'No se pudieron cargar los usuarios: '
              '${_responseMessage(usersResponse)}',
        );
      }

      if (!_isSuccess(coursesResponse)) {
        throw Exception(
          'No se pudieron cargar los ciclos: '
              '${_responseMessage(coursesResponse)}',
        );
      }

      final usersJson = jsonDecode(
        utf8.decode(usersResponse.bodyBytes),
      );

      final coursesJson = jsonDecode(
        utf8.decode(coursesResponse.bodyBytes),
      );

      if (usersJson is! List || coursesJson is! List) {
        throw const FormatException(
          'El servidor no ha devuelto las listas esperadas.',
        );
      }

      final loadedUsers = usersJson
          .map(
            (item) => UserItem.fromJson(
          Map<String, dynamic>.from(item as Map),
        ),
      )
          .toList();

      final loadedCourses = coursesJson
          .map(
            (item) => CourseItem.fromJson(
          Map<String, dynamic>.from(item as Map),
        ),
      )
          .toList();

      if (!mounted) return;

      setState(() {
        users = loadedUsers;
        courses = loadedCourses;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        errorMessage = e.toString().replaceFirst(
          'Exception: ',
          '',
        );
      });
    }
  }

  Future<UserItem?> cargarUsuarioPorId(int userId) async {
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.adminUsers}/$userId'),
        headers: requestHeaders,
      ).timeout(const Duration(seconds: 60));

      if (!mounted) return null;

      if (!_isSuccess(response)) {
        _showMessage(
          'No se pudieron cargar los datos del usuario: '
              '${_responseMessage(response)}',
        );
        return null;
      }

      final data = jsonDecode(
        utf8.decode(response.bodyBytes),
      );

      return UserItem.fromJson(
        Map<String, dynamic>.from(data as Map),
      );
    } catch (e) {
      _showMessage('Error cargando usuario: $e');
      return null;
    }
  }

  Future<bool> _confirmar({
    required String titulo,
    required String mensaje,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(titulo),
        content: Text(mensaje),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(false);
            },
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.of(dialogContext).pop(true);
            },
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    return result == true;
  }

  Future<void> borrarUsuario(UserItem user) async {
    final confirmed = await _confirmar(
      titulo: 'Eliminar usuario',
      mensaje: '¿Seguro que quieres eliminar al usuario '
          '"${user.username}"?\n\n'
          'Esta acción no se puede deshacer.',
    );

    if (!confirmed || !mounted) return;

    try {
      final response = await http.delete(
        Uri.parse('${ApiConfig.adminUsers}/${user.id}'),
        headers: requestHeaders,
      ).timeout(const Duration(seconds: 60));

      if (!mounted) return;

      if (_isSuccess(response)) {
        _showMessage(
          'Usuario "${user.username}" eliminado.',
        );
        await cargarDatos();
      } else {
        _showMessage(
          'Error al eliminar usuario: '
              '${_responseMessage(response)}',
        );
      }
    } catch (e) {
      _showMessage('Error al eliminar usuario: $e');
    }
  }

  Future<void> borrarCurso(CourseItem course) async {
    final confirmed = await _confirmar(
      titulo: 'Eliminar ciclo',
      mensaje: '¿Seguro que quieres eliminar el ciclo '
          '"${course.name}"?\n\n'
          'Se eliminarán sus relaciones de coordinación y '
          'resultados de aprendizaje. '
          'Esta acción no se puede deshacer.',
    );

    if (!confirmed || !mounted) return;

    try {
      final response = await http.delete(
        Uri.parse('${ApiConfig.courses}/${course.id}'),
        headers: requestHeaders,
      ).timeout(const Duration(seconds: 60));

      if (!mounted) return;

      if (_isSuccess(response)) {
        _showMessage(
          'Ciclo "${course.name}" eliminado.',
        );
        await cargarDatos();
      } else {
        _showMessage(
          'Error al eliminar ciclo: '
              '${_responseMessage(response)}',
        );
      }
    } catch (e) {
      _showMessage('Error al eliminar ciclo: $e');
    }
  }

  Future<void> resetPassword(UserItem user) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Resetear contraseña'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Introduce la nueva contraseña para '
                      '"${user.username}".',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: controller,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Nueva contraseña',
                    border: OutlineInputBorder(),
                  ),
                  validator: _required,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.of(dialogContext).pop(true);
                }
              },
              child: const Text('Guardar contraseña'),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;

      final response = await http.put(
        Uri.parse(
          '${ApiConfig.adminUsers}/${user.id}/reset-password',
        ),
        headers: requestHeaders,
        body: jsonEncode({
          'newPassword': controller.text.trim(),
        }),
      ).timeout(const Duration(seconds: 60));

      if (!mounted) return;

      if (_isSuccess(response)) {
        _showMessage(
          'Contraseña actualizada para "${user.username}".',
        );
      } else {
        _showMessage(
          'Error al actualizar contraseña: '
              '${_responseMessage(response)}',
        );
      }
    } catch (e) {
      _showMessage('Error al actualizar contraseña: $e');
    } finally {
      controller.dispose();
    }
  }

  String? _required(String? value) {
    return value == null || value.trim().isEmpty
        ? 'Este campo es obligatorio'
        : null;
  }

  Future<void> mostrarDialogUsuario({UserItem? user}) async {
    final isEditing = user != null;

    final usernameController = TextEditingController(
      text: user?.username ?? '',
    );

    final emailController = TextEditingController(
      text: user?.email ?? '',
    );

    final passwordController = TextEditingController();

    final dniController = TextEditingController(
      text: user?.coordinatorDni ?? '',
    );

    final nameController = TextEditingController(
      text: user?.coordinatorName ?? '',
    );

    final surnameController = TextEditingController(
      text: user?.coordinatorSurname ?? '',
    );

    const roles = [
      'ADMIN',
      'ADMINISTRACION',
      'COORDINADOR',
    ];

    final currentRole = user?.role.toUpperCase();

    String selectedRole = roles.contains(currentRole)
        ? currentRole!
        : 'ADMINISTRACION';

    final selectedCourseIds = user?.coordinatorCourses
        .map((course) => course.id)
        .toSet() ??
        <int>{};

    final formKey = GlobalKey<FormState>();

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              final isCoordinator =
                  selectedRole == 'COORDINADOR';

              return AlertDialog(
                title: Text(
                  isEditing ? 'Editar usuario' : 'Añadir usuario',
                ),
                content: SizedBox(
                  width: 540,
                  child: SingleChildScrollView(
                    child: Form(
                      key: formKey,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextFormField(
                            controller: usernameController,
                            decoration: const InputDecoration(
                              labelText: 'Nombre de usuario',
                              border: OutlineInputBorder(),
                            ),
                            validator: _required,
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: emailController,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Correo electrónico',
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) {
                              final requiredError = _required(value);

                              if (requiredError != null) {
                                return requiredError;
                              }

                              if (!value!.contains('@')) {
                                return 'Introduce un email válido';
                              }

                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            value: selectedRole,
                            decoration: const InputDecoration(
                              labelText: 'Rol',
                              border: OutlineInputBorder(),
                            ),
                            items: roles
                                .map(
                                  (role) => DropdownMenuItem(
                                value: role,
                                child: Text(role),
                              ),
                            )
                                .toList(),
                            onChanged: (value) {
                              if (value == null) return;

                              setDialogState(() {
                                selectedRole = value;

                                if (value != 'COORDINADOR') {
                                  selectedCourseIds.clear();
                                }
                              });
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: passwordController,
                            obscureText: true,
                            decoration: InputDecoration(
                              labelText: isEditing
                                  ? 'Nueva contraseña (opcional)'
                                  : 'Contraseña',
                              border: const OutlineInputBorder(),
                            ),
                            validator: (value) {
                              if (!isEditing) {
                                return _required(value);
                              }

                              return null;
                            },
                          ),
                          if (isCoordinator) ...[
                            const SizedBox(height: 22),
                            const Text(
                              'Datos del coordinador',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: dniController,
                              decoration: const InputDecoration(
                                labelText: 'DNI',
                                border: OutlineInputBorder(),
                              ),
                              validator: _required,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: nameController,
                              decoration: const InputDecoration(
                                labelText: 'Nombre',
                                border: OutlineInputBorder(),
                              ),
                              validator: _required,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: surnameController,
                              decoration: const InputDecoration(
                                labelText: 'Apellidos',
                                border: OutlineInputBorder(),
                              ),
                              validator: _required,
                            ),
                            const SizedBox(height: 20),
                            FormField<Set<int>>(
                              validator: (_) {
                                if (selectedCourseIds.isEmpty) {
                                  return 'Selecciona al menos un ciclo';
                                }

                                return null;
                              },
                              builder: (field) {
                                return Column(
                                  crossAxisAlignment:
                                  CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Ciclos coordinados',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    if (courses.isEmpty)
                                      const Text(
                                        'No hay ciclos disponibles.',
                                      )
                                    else
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: courses.map((course) {
                                          final selected =
                                          selectedCourseIds
                                              .contains(course.id);

                                          return FilterChip(
                                            label: Text(course.name),
                                            selected: selected,
                                            onSelected: (value) {
                                              setDialogState(() {
                                                if (value) {
                                                  selectedCourseIds.add(
                                                    course.id,
                                                  );
                                                } else {
                                                  selectedCourseIds
                                                      .remove(course.id);
                                                }
                                              });

                                              field.didChange(
                                                Set<int>.from(
                                                  selectedCourseIds,
                                                ),
                                              );
                                            },
                                          );
                                        }).toList(),
                                      ),
                                    if (field.hasError) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        field.errorText!,
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error,
                                        ),
                                      ),
                                    ],
                                  ],
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      Navigator.of(dialogContext).pop(false);
                    },
                    child: const Text('Cancelar'),
                  ),
                  FilledButton(
                    onPressed: () {
                      if (formKey.currentState!.validate()) {
                        Navigator.of(dialogContext).pop(true);
                      }
                    },
                    child: Text(
                      isEditing ? 'Guardar cambios' : 'Crear usuario',
                    ),
                  ),
                ],
              );
            },
          );
        },
      );

      if (confirmed != true || !mounted) return;

      final body = {
        'username': usernameController.text.trim(),
        'email': emailController.text.trim(),
        'role': selectedRole,
        'password': passwordController.text.trim().isEmpty
            ? null
            : passwordController.text.trim(),
        'courseIds': selectedRole == 'COORDINADOR'
            ? selectedCourseIds.toList()
            : <int>[],
        'coordinatorDni': selectedRole == 'COORDINADOR'
            ? dniController.text.trim()
            : null,
        'coordinatorName': selectedRole == 'COORDINADOR'
            ? nameController.text.trim()
            : null,
        'coordinatorSurname': selectedRole == 'COORDINADOR'
            ? surnameController.text.trim()
            : null,
      };

      final url = Uri.parse(
        isEditing
            ? '${ApiConfig.adminUsers}/${user.id}'
            : ApiConfig.adminUsers,
      );

      final response = await (isEditing
          ? http.put(
        url,
        headers: requestHeaders,
        body: jsonEncode(body),
      )
          : http.post(
        url,
        headers: requestHeaders,
        body: jsonEncode(body),
      ))
          .timeout(const Duration(seconds: 60));

      if (!mounted) return;

      if (_isSuccess(response)) {
        _showMessage(
          isEditing
              ? 'Usuario actualizado correctamente.'
              : 'Usuario creado correctamente.',
        );

        await cargarDatos();
      } else {
        _showMessage(
          'Error al guardar usuario: '
              '${_responseMessage(response)}',
        );
      }
    } catch (e) {
      _showMessage('Error al guardar usuario: $e');
    } finally {
      usernameController.dispose();
      emailController.dispose();
      passwordController.dispose();
      dniController.dispose();
      nameController.dispose();
      surnameController.dispose();
    }
  }

  Future<void> mostrarDialogCurso({CourseItem? course}) async {
    final isEditing = course != null;

    final nameController = TextEditingController(
      text: course?.name ?? '',
    );

    final acronymController = TextEditingController(
      text: course?.acronym ?? '',
    );

    final codeController = TextEditingController(
      text: course?.code ?? '',
    );

    final levelController = TextEditingController(
      text: course?.level?.toString() ?? '',
    );

    final formKey = GlobalKey<FormState>();

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            isEditing ? 'Editar ciclo' : 'Crear ciclo',
          ),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: 'Nombre del ciclo',
                        border: OutlineInputBorder(),
                      ),
                      validator: _required,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: acronymController,
                      decoration: const InputDecoration(
                        labelText: 'Acrónimo (ej. DAM)',
                        border: OutlineInputBorder(),
                      ),
                      validator: _required,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: codeController,
                      decoration: const InputDecoration(
                        labelText: 'Código',
                        border: OutlineInputBorder(),
                      ),
                      validator: _required,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: levelController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Nivel (1 o 2)',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        final level = int.tryParse(
                          value?.trim() ?? '',
                        );

                        if (level != 1 && level != 2) {
                          return 'Introduce 1 o 2';
                        }

                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'La asignación de ciclos a coordinadores '
                          'se realiza desde la edición del usuario.',
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop(false);
              },
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.of(dialogContext).pop(true);
                }
              },
              child: Text(
                isEditing ? 'Guardar cambios' : 'Crear ciclo',
              ),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;

      final body = {
        'name': nameController.text.trim(),
        'acronym': acronymController.text.trim(),
        'code': codeController.text.trim(),
        'level': int.parse(levelController.text.trim()),
      };

      final url = Uri.parse(
        isEditing
            ? '${ApiConfig.courses}/${course.id}'
            : ApiConfig.courses,
      );

      final response = await (isEditing
          ? http.put(
        url,
        headers: requestHeaders,
        body: jsonEncode(body),
      )
          : http.post(
        url,
        headers: requestHeaders,
        body: jsonEncode(body),
      ))
          .timeout(const Duration(seconds: 60));

      if (!mounted) return;

      if (_isSuccess(response)) {
        _showMessage(
          isEditing
              ? 'Ciclo actualizado correctamente.'
              : 'Ciclo creado correctamente.',
        );

        await cargarDatos();
      } else {
        _showMessage(
          'Error al guardar ciclo: '
              '${_responseMessage(response)}',
        );
      }
    } catch (e) {
      _showMessage('Error al guardar ciclo: $e');
    } finally {
      nameController.dispose();
      acronymController.dispose();
      codeController.dispose();
      levelController.dispose();
    }
  }

  Future<void> exportarEmpresasCsv() async {
    if (exportandoEmpresas) return;

    setState(() {
      exportandoEmpresas = true;
    });

    try {
      final response = await http.get(
        Uri.parse(
          '${ApiConfig.fullBaseUrl}/admin/exports/companies',
        ),
        headers: {
          'Authorization': 'Bearer ${widget.jwt}',
          'Accept': 'text/csv',
        },
      ).timeout(const Duration(seconds: 120));

      if (!mounted) return;

      if (response.statusCode == 401) {
        await secureStorage.delete(key: 'jwt');

        if (!mounted) return;

        _showMessage(
          'Sesión caducada. Vuelve a iniciar sesión.',
        );
        return;
      }

      if (response.statusCode == 403) {
        _showMessage(
          'No tienes permisos para exportar empresas y convenios.',
        );
        return;
      }

      if (response.statusCode != 200) {
        _showMessage(
          'No se pudo exportar el CSV: '
              '${_responseMessage(response)}',
        );
        return;
      }

      final contentType =
          response.headers['content-type']?.toLowerCase() ?? '';

      if (!contentType.contains('text/csv')) {
        _showMessage(
          'El servidor no ha devuelto un archivo CSV válido.',
        );
        return;
      }

      if (response.bodyBytes.isEmpty) {
        _showMessage('El archivo recibido está vacío.');
        return;
      }

      final documentBody = web.document.body;

      if (documentBody == null) {
        throw StateError(
          'No se ha podido acceder al documento del navegador.',
        );
      }

      final now = DateTime.now();
      final year = now.year.toString();
      final month = now.month.toString().padLeft(2, '0');
      final day = now.day.toString().padLeft(2, '0');

      final filename =
          'empresas_convenios_$year-$month-$day.csv';

      final blob = web.Blob(
        [response.bodyBytes.toJS].toJS,
        web.BlobPropertyBag(
          type: 'text/csv;charset=utf-8',
        ),
      );

      final objectUrl = web.URL.createObjectURL(blob);

      final anchor = web.HTMLAnchorElement()
        ..href = objectUrl
        ..download = filename
        ..style.display = 'none';

      try {
        documentBody.appendChild(anchor);
        anchor.click();
      } finally {
        anchor.remove();

        Timer(const Duration(seconds: 30), () {
          web.URL.revokeObjectURL(objectUrl);
        });
      }

      _showMessage(
        'Se ha solicitado la descarga del CSV de empresas y convenios.',
      );
    } on TimeoutException {
      _showMessage(
        'La exportación ha tardado demasiado. Inténtalo de nuevo.',
      );
    } catch (_) {
      _showMessage(
        'No se pudo descargar el CSV. Comprueba la conexión '
            'y vuelve a intentarlo.',
      );
    } finally {
      if (mounted) {
        setState(() {
          exportandoEmpresas = false;
        });
      }
    }
  }

  Widget _buildExportButton() {
    return FilledButton.icon(
      onPressed: exportandoEmpresas
          ? null
          : exportarEmpresasCsv,
      icon: exportandoEmpresas
          ? const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
        ),
      )
          : const Icon(Icons.download_outlined),
      label: Text(
        exportandoEmpresas
            ? 'Exportando…'
            : 'Exportar empresas y convenios',
      ),
      style: FilledButton.styleFrom(
        backgroundColor: accentColor,
        foregroundColor: Colors.black,
        padding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  Widget _buildExportSection() {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: Theme.of(context).dividerColor,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const description = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Exportación de datos',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Descarga todas las empresas con sus convenios '
                      'y representantes legales en formato CSV.',
                ),
              ],
            );

            if (constraints.maxWidth < 760) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  description,
                  const SizedBox(height: 16),
                  _buildExportButton(),
                ],
              );
            }

            return Row(
              children: [
                const Expanded(child: description),
                const SizedBox(width: 24),
                _buildExportButton(),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildUsersTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Usuarios (${users.length})',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => mostrarDialogUsuario(),
                icon: const Icon(Icons.person_add_outlined),
                label: const Text('Añadir'),
              ),
            ],
          ),
        ),
        Expanded(
          child: users.isEmpty
              ? const Center(
            child: Text('No hay usuarios registrados.'),
          )
              : ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            itemCount: users.length,
            separatorBuilder: (_, __) =>
            const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final user = users[index];

              return Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: Theme.of(context).dividerColor,
                  ),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: Text(
                    user.username,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(user.email),
                      const SizedBox(height: 4),
                      Text('Rol: ${user.role}'),
                      if (user.coordinatorCourses.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Ciclos: ${user.coordinatorCourses.map(
                                (course) => course.name,
                          ).join(', ')}',
                        ),
                      ],
                    ],
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Acciones del usuario',
                    onSelected: (action) async {
                      switch (action) {
                        case 'edit':
                          final completeUser =
                          await cargarUsuarioPorId(user.id);

                          if (!mounted ||
                              completeUser == null) {
                            return;
                          }

                          await mostrarDialogUsuario(
                            user: completeUser,
                          );
                          break;

                        case 'password':
                          await resetPassword(user);
                          break;

                        case 'delete':
                          await borrarUsuario(user);
                          break;
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text('Editar usuario'),
                      ),
                      PopupMenuItem(
                        value: 'password',
                        child: Text('Resetear contraseña'),
                      ),
                      PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          'Eliminar usuario',
                          style: TextStyle(
                            color: Colors.red,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCoursesTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Ciclos (${courses.length})',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => mostrarDialogCurso(),
                icon: const Icon(Icons.add),
                label: const Text('Añadir'),
              ),
            ],
          ),
        ),
        Expanded(
          child: courses.isEmpty
              ? const Center(
            child: Text('No hay ciclos registrados.'),
          )
              : ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            itemCount: courses.length,
            separatorBuilder: (_, __) =>
            const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final course = courses[index];

              final coordinators = users.where(
                    (user) => user.coordinatorCourses.any(
                      (assigned) => assigned.id == course.id,
                ),
              );

              return Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: Theme.of(context).dividerColor,
                  ),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  leading: const CircleAvatar(
                    child: Icon(Icons.school_outlined),
                  ),
                  title: Text(
                    course.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(
                        'Acrónimo: ${course.acronym} · '
                            'Código: ${course.code} · '
                            'Nivel: ${course.level ?? '-'}',
                      ),
                      const SizedBox(height: 4),
                      Text(
                        coordinators.isEmpty
                            ? 'Sin coordinador asignado'
                            : 'Coordinadores: ${coordinators.map(
                              (user) => user.username,
                        ).join(', ')}',
                      ),
                    ],
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Acciones del ciclo',
                    onSelected: (action) async {
                      if (action == 'edit') {
                        await mostrarDialogCurso(
                          course: course,
                        );
                      } else if (action == 'delete') {
                        await borrarCurso(course);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text('Editar ciclo'),
                      ),
                      PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          'Eliminar ciclo',
                          style: TextStyle(
                            color: Colors.red,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMainContent() {
    if (loading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (errorMessage != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 48,
                color: Colors.redAccent,
              ),
              const SizedBox(height: 16),
              Text(
                errorMessage!,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: cargarDatos,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    return TabBarView(
      children: [
        _buildUsersTab(),
        _buildCoursesTab(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Administración'),
          actions: [
            IconButton(
              tooltip: 'Actualizar usuarios y ciclos',
              onPressed: loading ? null : cargarDatos,
              icon: const Icon(Icons.refresh),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: _buildExportSection(),
              ),
              const TabBar(
                labelColor: accentColor,
                indicatorColor: accentColor,
                tabs: [
                  Tab(
                    icon: Icon(Icons.people_outline),
                    text: 'Usuarios',
                  ),
                  Tab(
                    icon: Icon(Icons.school_outlined),
                    text: 'Ciclos',
                  ),
                ],
              ),
              Expanded(
                child: _buildMainContent(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();

  return int.tryParse(value?.toString() ?? '') ?? 0;
}

Map<String, dynamic>? _asMap(dynamic value) {
  if (value is Map) {
    return Map<String, dynamic>.from(value);
  }

  return null;
}

class UserItem {
  final int id;
  final String username;
  final String email;
  final String role;

  final String? coordinatorDni;
  final String? coordinatorName;
  final String? coordinatorSurname;

  final List<CourseItem> coordinatorCourses;

  UserItem({
    required this.id,
    required this.username,
    required this.email,
    required this.role,
    this.coordinatorDni,
    this.coordinatorName,
    this.coordinatorSurname,
    required this.coordinatorCourses,
  });

  factory UserItem.fromJson(Map<String, dynamic> json) {
    final coordinator = _asMap(json['coordinator']);

    final rawCourses = json['coordinatorCourses'];

    final parsedCourses = <CourseItem>[];

    if (rawCourses is List) {
      for (final item in rawCourses) {
        final courseJson = _asMap(item);

        if (courseJson != null) {
          parsedCourses.add(
            CourseItem.fromJson(courseJson),
          );
        }
      }
    }

    return UserItem(
      id: _asInt(json['id']),
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      role: json['role']?.toString() ?? '',
      coordinatorDni:
      (json['coordinatorDni'] ?? coordinator?['dni'])
          ?.toString(),
      coordinatorName:
      (json['coordinatorName'] ?? coordinator?['name'])
          ?.toString(),
      coordinatorSurname:
      (json['coordinatorSurname'] ??
          coordinator?['surname'])
          ?.toString(),
      coordinatorCourses: parsedCourses,
    );
  }
}

class CourseItem {
  final int id;
  final String name;
  final String acronym;
  final String code;
  final int? level;

  CourseItem({
    required this.id,
    required this.name,
    required this.acronym,
    required this.code,
    this.level,
  });

  factory CourseItem.fromJson(Map<String, dynamic> json) {
    return CourseItem(
      id: _asInt(json['id']),
      name: json['name']?.toString() ?? '',
      acronym: json['acronym']?.toString() ?? '',
      code: json['code']?.toString() ?? '',
      level: json['level'] == null
          ? null
          : int.tryParse(json['level'].toString()),
    );
  }
}