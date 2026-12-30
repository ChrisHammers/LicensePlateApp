//
//  SettingsComponents.swift
//  LicensePlateApp
//
//  Created by Christopher Hammers on 11/11/25.
//

import SwiftUI

// MARK: - Setting Toggle Row

/// Reusable setting toggle row with card styling
/// Supports title, description, and optional detail text
struct SettingToggleRow: View {
    let title: String
    let description: String?
    let detail: String?
    @Binding var isOn: Bool
    
    init(title: String, description: String? = nil, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.description = description
        self.detail = detail
        self._isOn = isOn
    }
    
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .fixedSize(horizontal: false, vertical: true)
                
                if let description = description {
                    Text(description)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                        .fixedSize(horizontal: false, vertical: true)
                }
                
                if let detail = detail {
                    Text(detail)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            
            Toggle("", isOn: $isOn)
                .tint(Color.Theme.primaryBlue)
                .labelsHidden()
                .layoutPriority(0)
                .accessibilityLabel(title)
                .accessibilityValue(isOn ? "On".localized : "Off".localized)
                .accessibilityHint(description ?? title) //TODO: allow this to be passed in, I imagine title is useless since it's up above.
        }
        .padding(.vertical, 12) //TODO: allow changeable values since CountryRow has 8,12
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
    }
}

// MARK: - Setting Info Row

/// Reusable text-only info row with card styling
struct SettingInfoRow: View {
    let title: String
    let value: String
    let detail: String?
    
    init(title: String, value: String, detail: String? = nil) {
        self.title = title
        self.value = value
        self.detail = detail
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(.body, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            
            Text(value)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
            
            if let detail = detail {
                Text(detail)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown.opacity(0.7))
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(value)")
    }
}

// MARK: - Setting Editable Text Row

/// Reusable editable text row with card styling
///
/// `detail`, when present, renders as a caption under the field (e.g. FR-80 (F-36)'s
/// username-selection guidance copy). It is folded into the field's own accessibility
/// hint rather than left as a separate trailing VoiceOver stop, so the caption is
/// always read WITH the control it describes; the visual `Text(detail)` is then
/// hidden from the accessibility tree to avoid announcing it twice.
struct SettingEditableTextRow: View {
    let title: String
    @Binding var value: String
    let placeholder: String
    let detail: String?
    let onSave: () -> Void
    let onCancel: () -> Void
    var isDisabled: Bool = false
    
    @State private var isEditing = false
    @State private var editingValue: String = ""
    @FocusState private var isTextFieldFocused: Bool
    
    init(
        title: String,
        value: Binding<String>,
        placeholder: String = "Enter value".localized,
        detail: String? = nil,
        isDisabled: Bool = false,
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.title = title
        self._value = value
        self.placeholder = placeholder
        self.detail = detail
        self.isDisabled = isDisabled
        self.onSave = onSave
        self.onCancel = onCancel
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(.body, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            
            if isEditing {
                HStack(spacing: 12) {
                    TextField(placeholder, text: $editingValue)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .rounded))
                        .focused($isTextFieldFocused)
                        .disabled(isDisabled)
                        .accessibilityLabel(title)
                        .accessibilityHint(detail.map { "Enter %@".localized(title.lowercased()) + ". \($0)" } ?? "Enter %@".localized(title.lowercased()))
                        .accessibilityValue(editingValue)
                    
                    Button("Save".localized) {
                        value = editingValue
                        isEditing = false
                        onSave()
                    }
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(Color.Theme.primaryBlue)
                    )
                    .disabled(isDisabled)
                    .accessibilityLabel("Save %@".localized(title))
                    .accessibilityHint("Saves the %@".localized(title.lowercased()))
                    
                    Button("Cancel".localized) {
                        editingValue = value
                        isEditing = false
                        onCancel()
                    }
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .accessibilityLabel("Cancel editing %@".localized(title))
                    .accessibilityHint("Cancels editing and discards changes".localized)
                }
            } else {
              HStack(spacing: 8) {
                    Text(value)
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.Theme.cardBackground)
                        .onTapGesture {
                          if !isDisabled {
                            editingValue = value
                            isEditing = true
                            Task { @MainActor in
                              try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                              isTextFieldFocused = true
                            }
                          }
                        }
                    
                    Spacer()
                    
                if !isDisabled {
                  Image(systemName: "pencil")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .onTapGesture {
                      editingValue = value
                      isEditing = true
                      Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                        isTextFieldFocused = true
                      }
                    }
                    .disabled(isDisabled) //Isn't making it clear its disabled enough, so hiding.
                    .accessibilityLabel("Edit %@".localized(title))
                    .accessibilityHint(detail.map { "Double tap to edit %@".localized(title.lowercased()) + ". \($0)" } ?? "Double tap to edit %@".localized(title.lowercased()))
                    .accessibilityAddTraits(.isButton)
                }
                
                }
            }
            
            if let detail = detail {
                Text(detail)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown.opacity(0.7))
                    // Already folded into the field/edit-button accessibility hints
                    // above — hidden here so VoiceOver doesn't announce it twice.
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
        .onChange(of: value) { oldValue, newValue in
            if !isEditing {
                editingValue = newValue
            }
        }
        .onAppear {
            editingValue = value
        }
    }
}

// MARK: - Setting Share Data Toggle Row

/// Reusable toggle row for shareable data (email, phone, etc.) with optional editing
/// Combines toggle functionality with editable text field
struct SettingShareDataToggleRow: View {
    let title: String
    @Binding var value: String?
    let placeholder: String
    let detail: String?
    @Binding var isOn: Bool
    var isEditable: Bool = false
    let onSave: () -> Void
    let onCancel: () -> Void
    var isDisabled: Bool = false
    
    @State private var isEditing = false
    @State private var editingValue: String = ""
    @FocusState private var isTextFieldFocused: Bool
    
    init(
        title: String,
        value: Binding<String?>,
        placeholder: String = "Enter value",
        detail: String? = nil,
        isOn: Binding<Bool>,
        isEditable: Bool = false,
        isDisabled: Bool = false,
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.title = title
        self._value = value
        self.placeholder = placeholder
        self.detail = detail
        self._isOn = isOn
        self.isEditable = isEditable
        self.isDisabled = isDisabled
        self.onSave = onSave
        self.onCancel = onCancel
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Title and value row
          HStack {
            Text(title)
              .font(.system(.body, design: .rounded))
              .fontWeight(.semibold)
              .foregroundStyle(Color.Theme.primaryBlue)
            
            Text(isOn ? "Public: Allows friends to find you" : "Private: Only you can see this") // TODO: should I allow this to be set in init?
              .font(.system(.caption2, design: .rounded))
              .foregroundStyle(Color.Theme.softBrown.opacity(0.7))
              // Seen cut with "…" in Spanish on a phone (owner 2026-12-30: a cut text is always fixed).
              .neverCut()
            
             Spacer()
            
            Toggle("", isOn: $isOn)
              .tint(Color.Theme.primaryBlue)
              .labelsHidden()
          }
                
                if isEditing {
                    HStack(spacing: 12) {
                        TextField("Enter value", text: $editingValue)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.body, design: .rounded))
                            .focused($isTextFieldFocused)
                            .frame(maxWidth: 150)
                            .disabled(isDisabled)
                        
                        Button("Save".localized) {
                            value = editingValue.isEmpty ? nil : editingValue
                            isEditing = false
                            onSave()
                        }
                        .font(.system(.body, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(Color.Theme.primaryBlue)
                        )
                        .disabled(isDisabled)
                        
                        Button("Cancel") {
                            editingValue = value ?? ""
                            isEditing = false
                            onCancel()
                        }
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                    }
                } else {
                    HStack(spacing: 8) {
                        Text(value != nil && !value!.isEmpty ? value! : "Not set")
                            .font(.system(.body, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.Theme.cardBackground)
                            .onTapGesture {
                              if !isDisabled && isEditable {
                                editingValue = value ?? ""
                                isEditing = true
                                Task { @MainActor in
                                  try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                                  isTextFieldFocused = true
                                }
                              }
                            }
                      
                      Spacer()
                        
                        if isEditable {
                          if !isDisabled {
                            Image(systemName: "pencil")
                              .font(.system(size: 16, weight: .semibold))
                              .foregroundStyle(Color.Theme.primaryBlue)
                              .onTapGesture {
                                editingValue = value ?? ""
                                isEditing = true
                                Task { @MainActor in
                                    try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                                    isTextFieldFocused = true
                                }
                              }
                              .disabled(isDisabled) //Isn't making it clear its disabled enough, so hiding.
                          }
                        }
                    }
                }
            
            
            // Detail text
            if let detail = detail {
                Text(detail)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown.opacity(0.7))
            }
            
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
        .onAppear {
            editingValue = value ?? ""
        }
        .onChange(of: value) { oldValue, newValue in
            if !isEditing {
                editingValue = newValue ?? ""
            }
        }
    }
}

struct SettingShareDataToggleRow2: View {
    let title: String
    @Binding var value: String?
    let placeholder: String
    let detail: String?
    @Binding var isOn: Bool
    var isEditable: Bool = false
    let onSave: () -> Void
    let onCancel: () -> Void
    var isDisabled: Bool = false
    
    @State private var isEditing = false
    @State private var editingValue: String = ""
    @FocusState private var isTextFieldFocused: Bool
    
    init(
        title: String,
        value: Binding<String?>,
        placeholder: String = "Enter value",
        detail: String? = nil,
        isOn: Binding<Bool>,
        isEditable: Bool = false,
        isDisabled: Bool = false,
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.title = title
        self._value = value
        self.placeholder = placeholder
        self.detail = detail
        self._isOn = isOn
        self.isEditable = isEditable
        self.isDisabled = isDisabled
        self.onSave = onSave
        self.onCancel = onCancel
    }
    
    var body: some View {
   //     VStack(alignment: .leading, spacing: 12) {
            // Title and value row
          HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
              HStack {
                Text(title)
                  .font(.system(.body, design: .rounded))
                  .fontWeight(.semibold)
                  .foregroundStyle(Color.Theme.primaryBlue)
                
                Text(isOn ? "Public: Allows friends to find you" : "Private: Only you can see this") // TODO: should I allow this to be set in init?
                  .font(.system(.caption2, design: .rounded))
                  .foregroundStyle(Color.Theme.softBrown.opacity(0.7))
                  // Seen cut with "…" in Spanish on a phone (owner 2026-12-30: a cut text is always fixed).
                  .neverCut()
                
              }
              
                    
                    if isEditing {
                        HStack(spacing: 12) {
                            TextField("Enter value", text: $editingValue)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .rounded))
                                .focused($isTextFieldFocused)
                                .frame(maxWidth: 150)
                                .disabled(isDisabled)
                            
                            Button("Save".localized) {
                                value = editingValue.isEmpty ? nil : editingValue
                                isEditing = false
                                onSave()
                            }
                            .font(.system(.body, design: .rounded))
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(Color.Theme.primaryBlue)
                            )
                            .disabled(isDisabled)
                            
                            Button("Cancel") {
                                editingValue = value ?? ""
                                isEditing = false
                                onCancel()
                            }
                            .font(.system(.body, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                        }
                    } else {
                        HStack(spacing: 8) {
                            Text(value != nil && !value!.isEmpty ? value! : "Not set")
                                .font(.system(.body, design: .rounded))
                                .foregroundStyle(Color.Theme.softBrown)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.Theme.cardBackground)
                                .onTapGesture {
                                  if !isDisabled && isEditable {
                                    editingValue = value ?? ""
                                    isEditing = true
                                    Task { @MainActor in
                                      try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                                      isTextFieldFocused = true
                                    }
                                  }
                                }
                          
                          Spacer()
                            
                            if isEditable {
                              if !isDisabled {
                                Image(systemName: "pencil")
                                  .font(.system(size: 16, weight: .semibold))
                                  .foregroundStyle(Color.Theme.primaryBlue)
                                  .onTapGesture {
                                    editingValue = value ?? ""
                                    isEditing = true
                                    Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                                        isTextFieldFocused = true
                                    }
                                  }
                                  .disabled(isDisabled) //Isn't making it clear its disabled enough, so hiding.
                              }
                            }
                        }
                    }
              
                if let detail = detail {
                    Text(detail)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown.opacity(0.7))
                }
            }
            
             Spacer()
            
            Toggle("", isOn: $isOn)
              .tint(Color.Theme.primaryBlue)
              .labelsHidden()
          }
          
          
          
        //}
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
        .onAppear {
            editingValue = value ?? ""
        }
        .onChange(of: value) { oldValue, newValue in
            if !isEditing {
                editingValue = newValue ?? ""
            }
        }
    }
}

struct SettingShareDataToggleRow3: View {
    let title: String
    @Binding var value: String?
    let placeholder: String
    let detail: String?
    @Binding var isOn: Bool
    var isEditable: Bool = false
    let onSave: () -> Void
    let onCancel: () -> Void
    var isDisabled: Bool = false
    
    @State private var isEditing = false
    @State private var editingValue: String = ""
    @FocusState private var isTextFieldFocused: Bool
    
    init(
        title: String,
        value: Binding<String?>,
        placeholder: String = "Enter value".localized,
        detail: String? = nil,
        isOn: Binding<Bool>,
        isEditable: Bool = false,
        isDisabled: Bool = false,
        onSave: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.title = title
        self._value = value
        self.placeholder = placeholder
        self.detail = detail
        self._isOn = isOn
        self.isEditable = isEditable
        self.isDisabled = isDisabled
        self.onSave = onSave
        self.onCancel = onCancel
    }
    
    var body: some View {
   //     VStack(alignment: .leading, spacing: 12) {
            // Title and value row
          HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
              HStack {
                Text(title)
                  .font(.system(.body, design: .rounded))
                  .fontWeight(.semibold)
                  .foregroundStyle(Color.Theme.primaryBlue)
                
                Text(isOn ? "Public: Allows friends to find you".localized : "Private: Only you can see this".localized) // TODO: should I allow this to be set in init?
                  .font(.system(.caption2, design: .rounded))
                  .foregroundStyle(Color.Theme.softBrown.opacity(0.7))
                  // Seen cut with "…" in Spanish on a phone (owner 2026-12-30: a cut text is always fixed).
                  .neverCut()
                
                
                
                 Spacer()
                
                Toggle("", isOn: $isOn)
                  .tint(Color.Theme.primaryBlue)
                  .labelsHidden()
                  .accessibilityLabel("Show %@ to friends".localized(title))
              }
              
              if isEditing {
                        HStack(spacing: 12) {
                            TextField(placeholder, text: $editingValue)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .rounded))
                                .focused($isTextFieldFocused)
                                .frame(maxWidth: 150)
                                .disabled(isDisabled)
                            
                            Button("Save".localized) {
                                value = editingValue.isEmpty ? nil : editingValue
                                isEditing = false
                                onSave()
                            }
                            .font(.system(.body, design: .rounded))
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(Color.Theme.primaryBlue)
                            )
                            .disabled(isDisabled)
                            
                            Button("Cancel") {
                                editingValue = value ?? ""
                                isEditing = false
                                onCancel()
                            }
                            .font(.system(.body, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                        }
                    } else {
                        HStack(spacing: 8) {
                            Text(value != nil && !value!.isEmpty ? value! : "Not Set".localized)
                                .font(.system(.body, design: .rounded))
                                .foregroundStyle(Color.Theme.softBrown)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.Theme.cardBackground)
                                .onTapGesture {
                                  if !isDisabled && isEditable {
                                    editingValue = value ?? ""
                                    isEditing = true
                                    Task { @MainActor in
                                      try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                                      isTextFieldFocused = true
                                    }
                                  }
                                }
                          
                          Spacer()
                            
                            if isEditable {
                              if !isDisabled {
                                Image(systemName: "pencil")
                                  .font(.system(size: 16, weight: .semibold))
                                  .foregroundStyle(Color.Theme.primaryBlue)
                                  .onTapGesture {
                                    editingValue = value ?? ""
                                    isEditing = true
                                    Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
                                        isTextFieldFocused = true
                                    }
                                  }
                                  .disabled(isDisabled) //Isn't making it clear its disabled enough, so hiding.
                              }
                            }
                        }
                    }
              
                if let detail = detail {
                    Text(detail)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown.opacity(0.7))
                }
            }
          }
        //}
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
        .onAppear {
            editingValue = value ?? ""
        }
        .onChange(of: value) { oldValue, newValue in
            if !isEditing {
                editingValue = newValue ?? ""
            }
        }
    }
}

// MARK: - Setting Picker Row

/// Reusable picker row with card styling for selecting from multiple options
struct SettingPickerRow<T: Hashable & CaseIterable & RawRepresentable>: View where T.RawValue == String {
    let title: String
    let description: String?
    @Binding var selection: T
    let allCases: [T]
    
    init(title: String, description: String? = nil, selection: Binding<T>, allCases: [T] = Array(T.allCases)) {
        self.title = title
        self.description = description
        self._selection = selection
        self.allCases = allCases
    }
    
    var body: some View {
        SettingMenuRow(title: title, description: description) {
            Picker("", selection: $selection) {
                ForEach(allCases, id: \.self) { option in
                    Text(option.rawValue.localized)
                        .tag(option)
                }
            }
        }
    }
}

/// The layout of a dropdown row: title and description, then the picker given as `control`.
struct SettingMenuRow<Control: View>: View {
    let title: String
    let description: String?
    @ViewBuilder let control: Control

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
      // Stacked at accessibility text sizes: side by side, one squeezes the other out.
      let layout = dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
      layout {
        VStack(alignment: .leading, spacing: 6) {
          Text(title)
            .font(.system(.body, design: .rounded))
            .fontWeight(.semibold)
            .foregroundStyle(Color.Theme.primaryBlue)
          
          if let description = description {
            Text(description)
              .font(.system(.caption, design: .rounded))
              .foregroundStyle(Color.Theme.softBrown)
          }
        }
       // .frame(maxWidth: .infinity, alignment: .leading)
        .layoutPriority(1)
        
            control
            .pickerStyle(.menu)
            .tint(Color.Theme.primaryBlue)
         //   .frame(maxWidth: .infinity, alignment: .trailing)
            .layoutPriority(0)
            
           
        }
        .padding(.vertical, 12) //Not 100% sure why this is different than the rest for same result on top, but then is less on bottom
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .center)
        //.fixedSize(horizontal: true, vertical: false) // Ensures HStack takes up only the necessary horizontal space for its content
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
    }
}

// MARK: - Setting Navigation Row

/// Reusable navigation row with card styling (like Profile button)
struct SettingNavigationRow: View {
    let title: String
    let description: String
    let icon: String?
    let badgeCount: Int
    let action: () -> Void
    
    init(
        title: String,
        description: String,
        icon: String? = nil,
        badgeCount: Int = 0,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.description = description
        self.icon = icon
        self.badgeCount = badgeCount
        self.action = action
    }
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 20))
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(.body, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .labelFit(for: title, alignment: .leading)
                    
                    Text(description)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                        // Takes the height it needs: once the title above wraps, the row would
                        // otherwise cut this line instead (seen on the simulator 2026-12-18).
                        .fixedSize(horizontal: false, vertical: true)
                }
                
                Spacer()
                
                if badgeCount > 0 {
                    BadgeView(count: badgeCount, size: 20)
                        .accessibilityHidden(true)
                }
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.Theme.softBrown)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.Theme.cardBackground)
            )
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityHint(description)
        .accessibilityValue(badgeCount > 0 ? "social.inbox.a11y.pending_count".localized(badgeCount) : "")
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityLabelText: String {
        if badgeCount > 0 {
            return "\(title), \("social.inbox.a11y.pending_count".localized(badgeCount))"
        }
        return title
    }
}

// MARK: - Previews

#Preview("Toggle Row") {
    struct PreviewWrapper: View {
        @State private var isOn = false
        
        var body: some View {
            List {
                SettingToggleRow(
                    title: "Email Privacy",
                    description: "Control who can see your email",
                    detail: "Public - Allows friends to find you",
                    isOn: $isOn
                )
            }
            .listStyle(.insetGrouped)
            .background(Color.Theme.background)
        }
    }
    return PreviewWrapper()
}

#Preview("Info Row") {
    List {
        SettingInfoRow(
            title: "Email",
            value: "user@example.com",
            detail: "Private - Only you can see this"
        )
    }
    .listStyle(.insetGrouped)
    .background(Color.Theme.background)
}

#Preview("Editable Row") {
    struct PreviewWrapper: View {
        @State private var username = "User123"

        var body: some View {
            List {
                SettingEditableTextRow(
                    title: "Username",
                    value: $username,
                    placeholder: "Enter username",
                    detail: nil,
                    onSave: { print("Saved: \(username)") },
                    onCancel: { print("Cancelled") }
                )
            }
            .listStyle(.insetGrouped)
            .background(Color.Theme.background)
        }
    }
    return PreviewWrapper()
}

// FR-80 (F-36): the username-selection guidance caption, as `UserProfileView` renders
// it via `detail`. VoiceOver: tap "Edit Username" or focus the text field while
// editing — the caption is folded into that element's hint, not read separately.
#Preview("Editable Row — with FR-80 caption") {
    struct PreviewWrapper: View {
        @State private var username = "User123"

        var body: some View {
            List {
                SettingEditableTextRow(
                    title: "Username",
                    value: $username,
                    placeholder: "Enter username",
                    detail: "Pick a nickname — not your real name.".localized,
                    onSave: { print("Saved: \(username)") },
                    onCancel: { print("Cancelled") }
                )
            }
            .listStyle(.insetGrouped)
            .background(Color.Theme.background)
        }
    }
    return PreviewWrapper()
}

#Preview("Navigation Row") {
    List {
        SettingNavigationRow(
            title: "Profile",
            description: "Edit username and manage account",
            icon: "person.circle"
        ) {
            print("Navigate to profile")
        }
        SettingNavigationRow(
            title: "Friends",
            description: "Manage your friends and friend requests",
            icon: "person.2",
            badgeCount: 3
        ) {
            print("Navigate to friends")
        }
    }
    .listStyle(.insetGrouped)
    .background(Color.Theme.background)
}

#Preview("Share Data Toggle Row") {
    struct PreviewWrapper: View {
        @State private var email: String? = "user@example.com"
        @State private var isEmailPublic = false
        
        var body: some View {
            List {
                SettingShareDataToggleRow(
                    title: "Email",
                    value: $email,
                    isOn: $isEmailPublic,
                    isEditable: true,
                    onSave: {
                        print("Saved email: \(email ?? "nil")")
                    },
                    onCancel: {
                        print("Cancelled email edit")
                    }
                )
            }
            .listStyle(.insetGrouped)
            .background(Color.Theme.background)
        }
    }
    return PreviewWrapper()
}

