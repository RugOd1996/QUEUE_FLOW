import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:queue_flow/features/services/services_provider.dart';

import '../../core/error_mapper.dart';

/// Mode du formulaire : création ou modification.
class ServiceFormScreen extends ConsumerStatefulWidget {
  final String establishmentId;
  final Map<String, dynamic>? existingService; // null = création

  const ServiceFormScreen({
    super.key,
    required this.establishmentId,
    this.existingService,
  });

  bool get isEdit => existingService != null;

  @override
  ConsumerState<ServiceFormScreen> createState() => _ServiceFormScreenState();
}

class _ServiceFormScreenState extends ConsumerState<ServiceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descriptionCtrl;
  late final TextEditingController _durationCtrl;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingService;
    _nameCtrl = TextEditingController(text: existing?['name'] as String? ?? '');
    _descriptionCtrl = TextEditingController(
      text: existing?['description'] as String? ?? '',
    );
    _durationCtrl = TextEditingController(
      text: existing?['average_service_duration_minutes']?.toString() ?? '15',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descriptionCtrl.dispose();
    _durationCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final repo = ref.read(servicesRepositoryProvider);
      final duration = int.parse(_durationCtrl.text.trim());

      if (widget.isEdit) {
        await repo.update(
          serviceId: widget.existingService!['id'] as String,
          name: _nameCtrl.text.trim(),
          description: _descriptionCtrl.text.trim().isEmpty
              ? null
              : _descriptionCtrl.text.trim(),
          averageServiceDurationMinutes: duration,
        );
      } else {
        await repo.create(
          establishmentId: widget.establishmentId,
          name: _nameCtrl.text.trim(),
          description: _descriptionCtrl.text.trim().isEmpty
              ? null
              : _descriptionCtrl.text.trim(),
          averageServiceDurationMinutes: duration,
        );
      }

      if (mounted) {
        ref.invalidate(servicesByEstablishmentProvider(widget.establishmentId));
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() {
        _loading = false;
        _error = mapErrorToMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEdit ? 'Modifier le service' : 'Nouveau service'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nom *',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'Le nom est obligatoire';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _descriptionCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _durationCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Durée moyenne (minutes) *',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    final n = int.tryParse(v?.trim() ?? '');
                    if (n == null || n <= 0) {
                      return 'Doit être un nombre > 0';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 24),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                FilledButton(
                  onPressed: _loading ? null : _submit,
                  child: _loading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(widget.isEdit ? 'Enregistrer' : 'Créer'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
